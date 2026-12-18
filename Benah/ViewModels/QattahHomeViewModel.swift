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
        case actionNeeded, unpaid, paid, notYet, voteNow, voting, open, closed, finalised
    }

    let qattah: Qattah
    /// Who and what: "You organise · Equal split", "From Maryam · Receipt".
    let subtitle: String
    /// The money line: "BHD 12.000 of 40.000 paid", "Your share BHD 5.000".
    let detail: String
    let badge: Badge?
    /// The host's progress bar (0…1) while it's open; nil = no bar.
    var progress: Double?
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
}

@Observable
@MainActor
final class QattahHomeViewModel {
    private(set) var state: LoadState<QattahHomeSections> = .loading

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
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: - Sorting into sections

    private func makeSections(from qattahs: [Qattah], uid: String) -> QattahHomeSections {
        var sections = QattahHomeSections()
        let shown = qattahs.filter { !$0.hiddenFor.contains(uid) }
        for qattah in shown.sorted(by: { $0.createdAt > $1.createdAt }) {
            let isHost = qattah.hostId == uid
            let row = QattahRow(qattah: qattah,
                                subtitle: subtitle(for: qattah, uid: uid),
                                detail: detail(for: qattah, uid: uid),
                                badge: badge(for: qattah, uid: uid),
                                progress: isHost ? progress(for: qattah) : nil,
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
        case .equal, .custom:
            return !qattah.hasPaid(uid)
        case .itemised:
            // Still ticking: hasn't ticked anything yet. Finalised: hasn't paid their share.
            return qattah.isPicking ? (qattah.claims[uid] ?? []).isEmpty : !qattah.hasPaid(uid)
        case .target, .flexible:
            // Contributions are voluntary, so not giving is never "overdue".
            return false
        }
    }

    /// The one badge on a row. The host cares whether it's still open; a member cares
    /// whether they've paid (open or closed alike).
    private func badge(for qattah: Qattah, uid: String) -> QattahRow.Badge? {
        if qattah.hostId == uid {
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
            return qattah.hasPaid(uid) ? .paid : .unpaid
        case .itemised:
            if qattah.isPicking {
                // Still ticking: nothing to pay yet. No badge once I've ticked my items.
                return needsAction(qattah, uid: uid) && qattah.status == .open ? .actionNeeded : nil
            }
            return qattah.hasPaid(uid) ? .paid : .unpaid
        case .target, .flexible:
            return (qattah.paid[uid] ?? .zero) > .zero ? .paid : .notYet
        }
    }

    // MARK: - Card text

    /// Who and what kind: "You organise · Equal split" or "From Maryam Ali · Receipt".
    private func subtitle(for qattah: Qattah, uid: String) -> String {
        let who = qattah.hostId == uid ? "You organise" : "From \(names.names[qattah.hostId] ?? "the host")"
        return "\(who) · \(Self.kindLabel(qattah))"
    }

    /// The one money line under the title.
    private func detail(for qattah: Qattah, uid: String) -> String {
        let isHost = qattah.hostId == uid
        let myShare = qattah.shares[uid] ?? .zero
        switch qattah.kind {
        case .itemised where qattah.isPicking:
            if isHost {
                let ticked = qattah.items.count - qattah.unpickedItems.count
                return "\(ticked) of \(qattah.items.count) items ticked"
            }
            let mine = (qattah.claims[uid] ?? []).count
            return mine == 0 ? "Tick the items you had" : "You ticked \(mine) · waiting for the host"
        case .equal, .custom, .itemised:
            if isHost { return "\(qattah.collected.formatted()) of \(Self.number(qattah.total)) paid" }
            return qattah.hasPaid(uid) ? "You paid \(myShare.formatted())" : "Your share \(myShare.formatted())"
        case .target:
            return "\(qattah.collected.formatted()) of \(Self.number(qattah.target ?? .zero)) collected"
        case .flexible:
            return "\(qattah.collected.formatted()) collected"
        }
    }

    /// The host's bar while it's open; nil for flexible, receipts being ticked and finished ones.
    private func progress(for qattah: Qattah) -> Double? {
        guard !qattah.isFinished, !qattah.isPicking, qattah.kind != .flexible else { return nil }
        let goal = (qattah.kind == .target ? qattah.target : qattah.total) ?? .zero
        guard goal > .zero else { return nil }
        return min(1, Double(qattah.collected.fils) / Double(goal.fils))
    }

    private static func kindLabel(_ qattah: Qattah) -> String {
        if qattah.linkedLammahId != nil { return "Lammah costs" }
        switch qattah.kind {
        case .equal: return "Equal split"
        case .custom: return "Custom split"
        case .target: return "Target"
        case .flexible: return "Flexible"
        case .itemised: return "Receipt"
        }
    }

    /// "240.000" (no "BHD"), for "BHD 160.000 of 240.000".
    private static func number(_ money: Money) -> String {
        money.formatted().replacingOccurrences(of: "BHD ", with: "")
    }

    private func show(_ qattahs: [Qattah], uid: String) {
        let sections = makeSections(from: qattahs, uid: uid)
        state = sections.isEmpty ? .empty : .loaded(sections)
    }
}
