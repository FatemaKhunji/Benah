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

/// One row on the Qattah home screen.
struct QattahRow: Identifiable, Hashable {
    enum Badge: Hashable {
        case actionNeeded, unpaid, paid, notYet, voteNow, voting, open, closed, finalised
    }

    let qattah: Qattah
    let subtitle: String
    let badge: Badge?
    /// Closed, and you're a participant (not the host): the row is shown faded.
    var isDimmed = false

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
    private var names: [String: String] = [:]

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
                await loadNames(for: qattahs)
                let sections = makeSections(from: qattahs, uid: uid)
                state = sections.isEmpty ? .empty : .loaded(sections)
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: - Sorting into sections

    private func makeSections(from qattahs: [Qattah], uid: String) -> QattahHomeSections {
        var sections = QattahHomeSections()
        for qattah in qattahs.sorted(by: { $0.createdAt > $1.createdAt }) {
            let row = QattahRow(qattah: qattah,
                                subtitle: subtitle(for: qattah, uid: uid),
                                badge: badge(for: qattah, uid: uid),
                                isDimmed: qattah.hostId != uid
                                    && (qattah.status == .closed || qattah.status == .finalised))
            let isHost = qattah.hostId == uid
            if qattah.status == .closed || qattah.status == .finalised {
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

    // MARK: - Row text

    private func subtitle(for qattah: Qattah, uid: String) -> String {
        let isHost = qattah.hostId == uid
        let hostName = names[qattah.hostId] ?? "the host"
        let myShare = qattah.shares[uid] ?? .zero
        let progress = "\(qattah.collected.formatted()) of \(Self.number(qattah.total)) paid"

        if qattah.linkedLammahId != nil {
            return isHost ? "Linked to Lammah · \(progress)"
                          : "Linked to Lammah · your share \(myShare.formatted())"
        }

        switch qattah.kind {
        case .equal, .custom:
            let label = qattah.kind == .equal ? "Equal split" : "Custom split"
            return isHost ? "\(label) · \(progress)"
                          : "From \(hostName) · your share \(myShare.formatted())"
        case .target:
            let goal = Self.number(qattah.target ?? .zero)
            return isHost ? "Target · \(qattah.collected.formatted()) of \(goal)"
                          : "Target · hosted by \(hostName)"
        case .flexible:
            return isHost ? "Flexible · \(qattah.collected.formatted()) collected"
                          : "Flexible · hosted by \(hostName)"
        case .itemised:
            if qattah.isPicking {
                let ticked = qattah.items.count - qattah.unpickedItems.count
                if isHost { return "Receipt · \(ticked) of \(qattah.items.count) items ticked" }
                return (qattah.claims[uid] ?? []).isEmpty ? "From \(hostName) · tick your items"
                                                          : "From \(hostName) · waiting for the host"
            }
            return isHost ? "Receipt · \(progress)"
                          : "From \(hostName) · your share \(myShare.formatted())"
        }
    }

    /// "240.000" (no "BHD"), for "BHD 160.000 of 240.000".
    private static func number(_ money: Money) -> String {
        money.formatted().replacingOccurrences(of: "BHD ", with: "")
    }

    /// Fetches the names of hosts we haven't looked up yet.
    private func loadNames(for qattahs: [Qattah]) async {
        let missing = Set(qattahs.map(\.hostId)).subtracting(names.keys)
        for id in missing {
            if let user = try? await session.store.get(AppUser.self, at: FirestorePath.user(id)) {
                names[id] = user.fullName
            }
        }
    }
}
