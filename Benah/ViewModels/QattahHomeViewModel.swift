// QattahHomeViewModel.swift
// Task Q1 (Ghufran Shehab): the Qattah home screen.
//
// Listens to every Qattah the signed-in user is part of and sorts them into the
// sections of the Figma "QattahHome" screen:
//   • Needs your action  → someone else's Qattah where you still have to pay, pick items or vote
//   • You organise       → Qattahs you host that are still open
//   • You take part in   → other open Qattahs you're in
//   • Completed          → closed or finalised Qattahs

import Foundation
import Observation

/// One card on the Qattah home screen.
struct QattahRow: Identifiable, Hashable {
    enum Badge: Hashable {
        /// A payment I recorded is waiting for the host. / Payments are waiting for me, the host.
        case actionNeeded, unpaid, sent, toCheck, paid, notYet, voteNow, voting, open, closed, finalised
    }

    let qattah: Qattah
    /// The type, and for a member who it's from: "Equal split", "From Maryam · Receipt".
    let subtitle: String
    /// The big amount: "BHD 12.000". nil = only `note` is shown.
    let amount: String?
    /// What it is: "of 24.000", "your share", "Choose what you had and pay".
    let note: String
    let badge: Badge?
    /// Finished (closed or everyone paid): the card is shown faded and can be removed.
    var isFinished = false

    var id: String { qattah.id }
}

/// The four sections of the Qattah home screen.
struct QattahHomeSections {
    var needsAction: [QattahRow] = []
    var organise: [QattahRow] = []
    var takePart: [QattahRow] = []
    var completed: [QattahRow] = []

    var isEmpty: Bool {
        needsAction.isEmpty && organise.isEmpty && takePart.isEmpty && completed.isEmpty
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
        return QattahHomeSections(needsAction: keep(needsAction), organise: keep(organise),
                                  takePart: keep(takePart), completed: keep(completed))
    }
}

@Observable
@MainActor
final class QattahHomeViewModel {
    private(set) var state: LoadState<QattahHomeSections> = .loading
    /// Collections I'm invited to and haven't answered, newest first (the envelope).
    private(set) var invitations: [Qattah] = []

    private let session: AppSession
    /// userId → full name, so rows can say "From Maryam Ali".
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
                let onCards = Set(qattahs.flatMap { $0.peopleCounted.prefix(4) })
                let store = session.store
                Task { await MemberNames.shared.load(Array(onCards), from: store) }
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: - Sorting into sections

    private func makeSections(from qattahs: [Qattah], uid: String) -> QattahHomeSections {
        var sections = QattahHomeSections()
        let shown = qattahs.filter { !$0.hiddenFor.contains(uid) && !$0.invitedIds.contains(uid) }
        for qattah in shown.sorted(by: { $0.createdAt > $1.createdAt }) {
            let isHost = qattah.hostId == uid
            let money = money(for: qattah, uid: uid)
            let row = QattahRow(qattah: qattah,
                                subtitle: subtitle(for: qattah, uid: uid),
                                amount: money.amount, note: money.note,
                                badge: badge(for: qattah, uid: uid),
                                isFinished: qattah.isFinished)
            if qattah.isFinished {
                sections.completed.append(row)
            } else if !isHost && needsAction(qattah, uid: uid) {
                sections.needsAction.append(row)
            } else if isHost {
                sections.organise.append(row)
            } else {
                sections.takePart.append(row)
            }
        }
        return sections
    }

    /// Removes a finished Qattah from my list only (everyone else still sees it).
    func hide(_ qattah: Qattah) async throws {
        guard let uid = session.userId else { return }
        _ = try await session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattah.id)") { latest in
            if !latest.hiddenFor.contains(uid) { latest.hiddenFor.append(uid) }
        }
    }

    /// Does this person still have to do something in someone else's Qattah?
    private func needsAction(_ qattah: Qattah, uid: String) -> Bool {
        if qattah.status == .voting {
            return qattah.votes[uid] == nil
        }
        switch qattah.kind {
        case .equal, .custom, .itemised:
            return !qattah.hasPaid(uid) && qattah.waitingPayment(of: uid) == nil
        case .target, .flexible:
            // Contributions are voluntary, so not giving is never "overdue".
            return false
        }
    }

    /// The one badge on a row. The host cares whether it's still open; a member cares
    /// whether they've paid (open or closed alike).
    private func badge(for qattah: Qattah, uid: String) -> QattahRow.Badge? {
        if qattah.hostId == uid {
            if !qattah.waitingPayments.isEmpty { return .toCheck }
            if qattah.isSettled && qattah.status == .open { return .closed }
            switch qattah.status {
            case .open: return .open
            case .closed: return .closed
            case .finalised: return .finalised
            case .voting: return .voting
            }
        }
        if qattah.status == .voting { return qattah.votes[uid] == nil ? .voteNow : .voting }
        switch qattah.kind {
        case .equal, .custom:
            if qattah.hasPaid(uid) { return .paid }
            return qattah.waitingPayment(of: uid) != nil ? .sent : .unpaid
        case .itemised:
            if qattah.hasPaid(uid) { return .paid }
            guard qattah.isPicking else { return .unpaid }
            return qattah.isFinished ? nil : .actionNeeded // hasn't chosen yet
        case .target, .flexible:
            if qattah.waitingPayment(of: uid) != nil { return .sent }
            return (qattah.paid[uid] ?? .zero) > .zero ? .paid : .notYet
        }
    }

    // MARK: - Card text

    private func subtitle(for qattah: Qattah, uid: String) -> String {
        let kind = Self.kindLabel(qattah)
        return qattah.hostId == uid ? kind : "From \(names.names[qattah.hostId] ?? "the host") · \(kind)"
    }

    /// The money line: the host sees what came in, a member sees their own share.
    private func money(for qattah: Qattah, uid: String) -> (amount: String?, note: String) {
        let collected = qattah.collected.formatted()
        switch qattah.kind {
        case .flexible:
            return (collected, "collected")
        case .target:
            return (collected, "of \(Self.number(qattah.target ?? .zero))")
        case .equal, .custom, .itemised:
            if qattah.hostId == uid { return (collected, "of \(Self.number(qattah.total))") }
            if qattah.isPicking && !qattah.hasPaid(uid) {
                return (nil, qattah.isFinished ? "You didn't choose anything" : "Choose what you had and pay")
            }
            return ((qattah.shares[uid] ?? .zero).formatted(), qattah.hasPaid(uid) ? "you paid" : "your share")
        }
    }

    private static func kindLabel(_ qattah: Qattah) -> String {
        if qattah.linkedLammahId != nil { return "Lammah costs" }
        switch qattah.kind {
        case .equal: return "Equal split"
        case .custom: return "Custom split"
        case .target: return "Target collection"
        case .flexible: return "Flexible collection"
        case .itemised: return "Receipt"
        }
    }

    /// "240.000" (no "BHD"), for "BHD 160.000 / 240.000".
    private static func number(_ money: Money) -> String {
        money.formatted().replacingOccurrences(of: "BHD ", with: "")
    }

    private func show(_ qattahs: [Qattah], uid: String) {
        invitations = qattahs.filter { $0.isInvited(uid) }.sorted { $0.createdAt > $1.createdAt }
        let sections = makeSections(from: qattahs, uid: uid)
        state = sections.isEmpty ? .empty : .loaded(sections)
    }
}
