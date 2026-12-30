// QattahHomeViewModel.swift
// Task Q1 (Ghufran Shehab): the Qattah home screen.
//
// Listens to every Qattah the signed-in user is part of and sorts them into the
// sections of the Figma "QattahHome" screen:
//   • You organise       → Qattahs you host that are still open
//   • You take part in   → other open Qattahs you're in, paid or not (the badge says which)
//   • Completed          → closed or finalised Qattahs, on their own page

import Foundation
import Observation

/// One card on the Qattah home screen.
struct QattahRow: Identifiable, Hashable {
    enum Badge: Hashable {
        // sent: my payment is waiting for the host. toCheck: payments are waiting for me, the host.
        // Open and closed have no badge: a finished card is faded and in Completed.
        // contributed / notContributed: collections, where giving is voluntary.
        case unpaid, sent, toCheck, paid, contributed, notContributed, voteNow, voting
    }

    let qattah: Qattah
    /// The big amount: "BHD 12.000".
    let amount: String
    /// What it is: "of 24.000", "your share".
    let note: String
    let badge: Badge?
    /// Finished (closed or everyone paid): the card is shown faded and can be removed.
    var isFinished = false

    var id: String { qattah.id }
}

/// The three sections of the Qattah home screen.
struct QattahHomeSections {
    var organise: [QattahRow] = []
    var takePart: [QattahRow] = []
    var completed: [QattahRow] = []

    var isEmpty: Bool {
        organise.isEmpty && takePart.isEmpty && completed.isEmpty
    }

    /// The filter button on the Qattah home.
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", splits = "Splits", collections = "Collections"
        var id: Self { self }
    }

    func only(_ filter: Filter) -> QattahHomeSections {
        func keep(_ rows: [QattahRow]) -> [QattahRow] {
            filter == .all ? rows : rows.filter { $0.qattah.isCollection == (filter == .collections) }
        }
        return QattahHomeSections(organise: keep(organise), takePart: keep(takePart), completed: keep(completed))
    }
}

extension Qattah {
    /// Everyone in it, for the circles and the list they open: the host, the others in their
    /// order, and last those who haven't accepted.
    var everyone: [String] {
        let others = currentIds.filter { $0 != hostId }
        return currentIds.filter { $0 == hostId }
            + others.filter { !invitedIds.contains($0) } + others.filter { invitedIds.contains($0) }
    }
}

@Observable
@MainActor
final class QattahHomeViewModel {
    private(set) var state: LoadState<QattahHomeSections> = .loading
    /// Collections I'm invited to and haven't answered, newest first (the envelope).
    private(set) var invitations: [Qattah] = []

    private let session: AppSession
    /// userId → full name, so an invitation can say who it's from.
    private var names: MemberNames { MemberNames.shared }

    init(session: AppSession) {
        self.session = session
    }

    /// Starts live updates. Call from the view's `.task { }`.
    func start() async {
        guard let uid = session.userId else {
            state = .empty
            return
        }
        do {
            let stream = session.store.listen(Qattah.self, in: FirestorePath.qattahs,
                                              whereArray: "participantIds", contains: uid)
            for try await qattahs in stream {
                QattahAutoClose.check(qattahs, me: uid, session: session)
                // Show the list straight away; host names fill in once loaded (like the
                // Lammah and Jam'iya tabs), instead of waiting for every name first.
                show(qattahs, uid: uid)
                let missing = Set(qattahs.map(\.hostId)).filter { names.names[$0] == nil }
                if !missing.isEmpty {
                    await names.load(Array(missing), from: session.store)
                    show(qattahs, uid: uid)
                }
                // The initials on the cards; the rest load when the list of people is opened.
                let onCards = Set(qattahs.flatMap { $0.everyone.prefix(3) })
                let store = session.store
                Task { await MemberNames.shared.load(Array(onCards), from: store) }
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: - Sorting into sections

    /// Each one goes in exactly one section, newest first.
    nonisolated static func makeSections(from qattahs: [Qattah], uid: String) -> QattahHomeSections {
        var sections = QattahHomeSections()
        let shown = qattahs.filter { !$0.hiddenFor.contains(uid) && $0.joinedIds.contains(uid) }
        for qattah in shown.sorted(by: { $0.createdAt > $1.createdAt }) {
            let isHost = qattah.hostId == uid
            let money = money(for: qattah, uid: uid)
            let row = QattahRow(qattah: qattah,
                                amount: money.amount, note: money.note,
                                badge: badge(for: qattah, uid: uid),
                                isFinished: qattah.isFinished)
            if qattah.isFinished {
                sections.completed.append(row)
            } else if isHost {
                sections.organise.append(row)
            } else {
                sections.takePart.append(row)
            }
        }
        return sections
    }

    /// Removes a finished Qattah from my list only (everyone else still sees it).
    /// `isHidden` false is the undo: only my own id changes, whatever happened meanwhile.
    func hide(_ qattah: Qattah, _ isHidden: Bool = true) async throws {
        guard let uid = session.userId else { return }
        _ = try await session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattah.id)") { latest in
            guard latest.hiddenFor.contains(uid) != isHidden else { return }
            if isHidden { latest.hiddenFor.append(uid) } else { latest.hiddenFor.removeAll { $0 == uid } }
        }
    }

    /// The one badge on a row. The host sees payments to check; a member sees whether
    /// they've paid (open or closed alike). In a collection both see if they gave something.
    private nonisolated static func badge(for qattah: Qattah, uid: String) -> QattahRow.Badge? {
        if qattah.hostId == uid {
            if !qattah.waitingPayments.isEmpty { return .toCheck }
            if qattah.status == .voting { return .voting }
            return qattah.isCollection ? contribution(to: qattah, uid: uid) : nil
        }
        if qattah.status == .voting { return qattah.votes[uid] == nil ? .voteNow : .voting }
        switch qattah.kind {
        case .equal, .custom, .itemised:
            if qattah.hasPaid(uid) { return .paid }
            if qattah.waitingPayment(of: uid) != nil { return .sent }
            // Finished, and they had nothing on the receipt: they owe nothing.
            if qattah.isPicking, qattah.isFinished, qattah.shares[uid] == nil { return nil }
            return .unpaid
        case .target, .flexible:
            if qattah.waitingPayment(of: uid) != nil { return .sent }
            return contribution(to: qattah, uid: uid)
        }
    }

    /// Finished, and I gave nothing: nothing to say, because I can't any more.
    private nonisolated static func contribution(to qattah: Qattah, uid: String) -> QattahRow.Badge? {
        if (qattah.paid[uid] ?? .zero) > .zero { return .contributed }
        return qattah.isFinished ? nil : .notContributed
    }

    // MARK: - Card text

    /// The money line: the host sees what came in, a member sees their own share.
    private nonisolated static func money(for qattah: Qattah, uid: String) -> (amount: String, note: String) {
        let collected = qattah.collected.formatted()
        switch qattah.kind {
        case .flexible:
            return (collected, "collected")
        case .target:
            return (collected, "of \(Self.number(qattah.target ?? .zero))")
        case .equal, .custom, .itemised:
            if qattah.hostId == uid { return (collected, "of \(Self.number(qattah.total))") }
            // A receipt they haven't chosen from: no share yet, so what everyone paid.
            if qattah.isPicking, qattah.shares[uid] == nil {
                return (collected, "of \(Self.number(qattah.total)) paid")
            }
            return ((qattah.shares[uid] ?? .zero).formatted(), qattah.hasPaid(uid) ? "you paid" : "your share")
        }
    }

    /// "240.000" (no "BHD"), for "BHD 160.000 / 240.000".
    private nonisolated static func number(_ money: Money) -> String {
        money.formatted().replacingOccurrences(of: "BHD ", with: "")
    }

    private func show(_ qattahs: [Qattah], uid: String) {
        invitations = qattahs.filter { $0.isInvited(uid) }.sorted { $0.createdAt > $1.createdAt }
        let sections = Self.makeSections(from: qattahs, uid: uid)
        state = sections.isEmpty ? .empty : .loaded(sections)
    }
}
