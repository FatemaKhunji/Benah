// QattahDetailViewModel.swift
// Tasks Q2–Q5 (Ghufran Shehab): one Qattah, for the host and for members.
//   • Equal / custom split: who paid, pay my share, host marks paid and reminds unpaid
//   • Target / flexible collection: progress, contribute any amount, host ends the collection
//
// 💳 Payments are SIMULATED (see README): `pay` saves a PaymentRecord and updates
// who has paid. When P1 (shared payment flow) is ready, `pay` can open it instead.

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

    /// Simulated payment by the signed-in user. Returns true when it worked.
    func pay(_ amount: Money) async -> Bool {
        guard var qattah, amount > .zero else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let record = PaymentRecord(id: session.store.newId(), payerId: uid, amount: amount,
                                       method: .benefitPay, module: .qattah, groupId: qattah.id,
                                       status: .succeeded)
            try await session.store.set(record, at: "\(FirestorePath.payments)/\(record.id)")
            qattah.paid[uid] = (qattah.paid[uid] ?? .zero) + amount
            try await save(qattah)
            session.analytics.log(.paymentCompleted, ["module": "qattah"])
            if qattah.hostId != uid {
                let payer = session.currentUser?.fullName ?? "A member"
                try? await session.notifications.send(
                    to: [qattah.hostId], kind: .paymentReceived, module: .qattah,
                    title: "\(payer) paid \(amount.formatted())", body: qattah.title, groupId: qattah.id)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Host: record that a member paid outside the app (cash, transfer).
    func markPaid(_ userId: String) async {
        guard var qattah, isHost, let share = qattah.shares[userId] else { return }
        qattah.paid[userId] = share
        let updated = qattah
        await perform { try await self.save(updated) }
    }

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
        guard var qattah, isHost else { return }
        qattah.status = .closed
        let updated = qattah
        await perform { try await self.save(updated) }
    }

    // MARK: - Helpers

    private func save(_ qattah: Qattah) async throws {
        try await session.store.set(qattah, at: "\(FirestorePath.qattahs)/\(qattah.id)")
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
