// PaymentService.swift
// Simulated payments (task P1). NO real money moves: there is no bank, card or
// Apple Pay connection, because those need paid accounts and a company.
// What IS real: the payment is saved in Firestore, the group is marked as paid,
// and the people involved get an in-app notification. So the group sees who paid.
//
// Steps of `pay(...)`:
//   1. save payments/{id} with status "processing"
//   2. wait ~1.8 s (pretend the bank is working)
//   3. save the result: "succeeded" or "failed"
//   4. if it succeeded: mark the group as paid, notify people, log Analytics
//
// Use it from a view model: `try await session.payments.pay(request, method: .card, payer: user)`

import Foundation

enum PaymentError: LocalizedError {
    case declined
    case nothingToPay

    var errorDescription: String? {
        switch self {
        case .declined: "Your bank declined the payment. You have not been charged and your status is still Unpaid."
        case .nothingToPay: "There is nothing left to pay."
        }
    }
}

/// What happened after a successful payment.
struct PaymentOutcome: Hashable, Sendable {
    var record: PaymentRecord
    /// For a Qattah: how many people have paid now, and out of how many (host not counted).
    var paidCount: Int?
    var peopleCount: Int?
}

@MainActor
final class PaymentService {
    private let store: DataStore
    private let notifications: NotificationService
    private let analytics: AnalyticsService

    /// How long the pretend bank takes. Shorter in previews.
    var processingTime: Duration = .milliseconds(1800)

    init(store: DataStore, notifications: NotificationService, analytics: AnalyticsService) {
        self.store = store
        self.notifications = notifications
        self.analytics = analytics
    }

    /// Runs one simulated payment. Throws `PaymentError.declined` when `simulateDecline` is true.
    func pay(_ request: PaymentRequest,
             method: PaymentRecord.Method,
             payer: AppUser,
             simulateDecline: Bool = false) async throws -> PaymentOutcome {
        guard request.amount > .zero else { throw PaymentError.nothingToPay }

        // 1. Save the attempt, so there is a record even if the app closes now.
        var record = PaymentRecord(id: store.newId(), payerId: payer.id, amount: request.amount,
                                   method: method, module: request.module,
                                   groupId: request.target.groupId, round: request.target.round,
                                   reference: Self.makeReference(), paidTo: request.paidTo)
        let path = "\(FirestorePath.payments)/\(record.id)"
        try await store.set(record, at: path)

        // 2. Pretend the bank is working.
        try await Task.sleep(for: processingTime)

        // 3. Save the result.
        if simulateDecline {
            record.status = .failed
            try await store.set(record, at: path)
            throw PaymentError.declined
        }
        record.status = .succeeded
        try await store.set(record, at: path)

        // 4. Update the group, tell people, count it.
        var outcome = PaymentOutcome(record: record)
        try await markGroupPaid(request, payerId: payer.id, outcome: &outcome)

        // A notification that fails to send must not turn a finished payment into an error.
        try? await notifications.send(to: request.notifyUserIds.filter { $0 != payer.id },
                                      kind: .paymentReceived,
                                      module: request.module,
                                      title: "\(payer.fullName) paid \(request.amount.formatted())",
                                      body: request.paidTo,
                                      groupId: request.target.groupId,
                                      referenceId: record.id)
        analytics.log(.paymentCompleted, ["module": request.module.rawValue, "method": method.rawValue])
        return outcome
    }

    /// Writes "this person has paid" on the group document.
    /// If the group document doesn't exist (e.g. the developer demo on Firebase) we skip this step.
    private func markGroupPaid(_ request: PaymentRequest, payerId: String,
                               outcome: inout PaymentOutcome) async throws {
        switch request.target {
        case .jamiyaRound(let jamiyaId, let round):
            let path = "\(FirestorePath.jamiyas)/\(jamiyaId)"
            guard var jamiya = try await store.get(Jamiya.self, at: path),
                  jamiya.currentRound == round else { return }
            jamiya.paidThisRound[payerId] = true
            try await store.set(jamiya, at: path)

        case .qattahShare(let qattahId):
            try await addToQattah(qattahId, payerId: payerId, amount: request.amount, outcome: &outcome)

        case .lammahCosts(_, let linkedQattahId):
            // Recorded ONCE: in the linked Qattah. The Lammah screen reads it from there.
            if let linkedQattahId {
                try await addToQattah(linkedQattahId, payerId: payerId, amount: request.amount, outcome: &outcome)
            }
        }
    }

    private func addToQattah(_ qattahId: String, payerId: String, amount: Money,
                             outcome: inout PaymentOutcome) async throws {
        let path = "\(FirestorePath.qattahs)/\(qattahId)"
        guard var qattah = try await store.get(Qattah.self, at: path) else { return }
        qattah.paid[payerId, default: .zero] = qattah.paid[payerId, default: .zero] + amount
        try await store.set(qattah, at: path)

        let payers = qattah.participantIds.filter { $0 != qattah.hostId }
        outcome.peopleCount = payers.count
        outcome.paidCount = payers.filter { qattah.hasPaid($0) }.count
    }

    /// "BN-2612-0458": BN, year + month, 4 random digits. Easy to read out on the phone.
    private static func makeReference(date: Date = .now) -> String {
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        let yearMonth = String(format: "%02ld%02ld", (parts.year ?? 0) % 100, parts.month ?? 0)
        return "BN-\(yearMonth)-\(String(format: "%04ld", Int.random(in: 0...9999)))"
    }
}
