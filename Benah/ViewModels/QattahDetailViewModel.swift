// QattahDetailViewModel.swift
// Tasks Q2–Q5 (Ghufran Shehab): one Qattah, for the host and for members.
//   • Equal / custom split: who paid, pay my share, host marks paid (with undo) and reminds unpaid
//   • Target / flexible collection: progress, contribute any amount, host ends the collection
//
// 💳 There is no in-app "Pay" button yet: it waits for the team's shared payment flow
// (task P1). Until then the host records who paid (cash or transfer) with "Mark paid".

import Foundation
import Observation

@Observable
@MainActor
final class QattahDetailViewModel {
    let qattahId: String

    private(set) var state: LoadState<Qattah> = .loading
    private(set) var isWorking = false
    var errorMessage: String?

    private let session: AppSession
    private var names: [String: String] = [:]

    init(qattahId: String, session: AppSession) {
        self.qattahId = qattahId
        self.session = session
    }

    var uid: String { session.userId ?? "" }

    var qattah: Qattah? { state.value }

    var isHost: Bool { qattah?.hostId == uid }

    var isOpen: Bool { qattah?.status == .open }

    /// Members who still owe money (equal / custom), host not included.
    var unpaidIds: [String] {
        guard let qattah, qattah.kind == .equal || qattah.kind == .custom else { return [] }
        return qattah.participantIds.filter { $0 != qattah.hostId && !qattah.hasPaid($0) }
    }

    /// What the signed-in member still has to pay (equal / custom).
    var myAmountDue: Money {
        guard let qattah, let share = qattah.shares[uid] else { return .zero }
        let due = share - (qattah.paid[uid] ?? .zero)
        return due > .zero ? due : .zero
    }

    func name(for userId: String) -> String {
        userId == uid ? "You" : (names[userId] ?? "Member")
    }

    // MARK: - Loading

    func start() async {
        do {
            let stream = session.store.listen(Qattah.self, in: FirestorePath.qattahs,
                                              whereArray: "participantIds", contains: uid)
            for try await qattahs in stream {
                guard let qattah = qattahs.first(where: { $0.id == qattahId }) else {
                    state = .failed("This Qattah isn't available any more.")
                    continue
                }
                await loadNames(qattah.participantIds)
                state = .loaded(qattah)
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func loadNames(_ ids: [String]) async {
        for id in ids where names[id] == nil {
            if let user = try? await session.store.get(AppUser.self, at: FirestorePath.user(id)) {
                names[id] = user.fullName
            }
        }
    }

    // MARK: - Actions

    var hostName: String {
        guard let qattah else { return "the host" }
        return qattah.hostId == uid ? "yourself" : (names[qattah.hostId] ?? "the host")
    }

    /// What's still missing to reach the target (target collections only).
    var leftToTarget: Money {
        guard let qattah, let target = qattah.target, target > qattah.collected else { return .zero }
        return target - qattah.collected
    }

    /// The last "Mark paid", kept so the host can undo it (change note 2).
    private(set) var lastMarked: (userId: String, previous: Money?)?

    /// Host: record that a member paid outside the app (cash, transfer).
    func markPaid(_ userId: String) async {
        guard let qattah, isHost, let share = qattah.shares[userId] else { return }
        lastMarked = (userId, qattah.paid[userId])
        // Only this person's entry changes, inside a transaction, so two taps at once can't overwrite each other.
        await perform { try await self.change { $0.paid[userId] = share } }
    }

    /// Host: undo the last "Mark paid": the member goes back to what they had paid before.
    func undoMarkPaid() async {
        guard isHost, let last = lastMarked else { return }
        lastMarked = nil
        await perform { try await self.change { $0.paid[last.userId] = last.previous } }
    }

    func clearUndo() { lastMarked = nil }

    /// Host: remind everyone who hasn't paid. Returns the toast text.
    func remindUnpaid() async -> String? {
        guard let qattah, isHost else { return nil }
        let ids = unpaidIds
        guard !ids.isEmpty else { return nil }
        await perform {
            for id in ids {
                let due = (qattah.shares[id] ?? .zero) - (qattah.paid[id] ?? .zero)
                try await self.session.notifications.send(
                    to: [id], kind: .reminder, module: .qattah,
                    title: "Reminder: \(qattah.title)", body: "Your share is \(due.formatted()).",
                    groupId: qattah.id)
            }
        }
        let list = ids.map { name(for: $0) }
        return "Reminder sent to " + Self.join(list)
    }

    /// Host: close the Qattah. Members can no longer pay or contribute; records stay.
    func close() async {
        guard isHost else { return }
        await perform { try await self.change { $0.status = .closed } }
    }

    // MARK: - Helpers

    /// Reads the newest copy, applies `edit` and saves it as one transaction
    /// (if someone else saved in between, Firestore runs `edit` again on their copy).
    private func change(_ edit: @escaping @Sendable (inout Qattah) -> Void) async throws {
        _ = try await session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattahId)") { edit(&$0) }
    }

    private func perform(_ work: @escaping () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await work()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// ["Ahmed", "Noor", "Ali"] → "Ahmed, Noor and Ali"
    private static func join(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}
