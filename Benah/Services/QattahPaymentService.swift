// QattahPaymentService.swift
// Simulated payments for Qattah (tasks Q2–Q4 with P1). NO real money moves: there is
// no bank, card or Apple Pay connection. What IS real: a payment record is saved in
// Firestore, the Qattah shows the person as paid, and the host gets a notification.
//
// Steps of `pay(...)`:
//   1. check the Qattah is still open and the amount is allowed
//   2. wait a moment (pretend the bank is working)
//   3. in ONE transaction: add the amount to `paid[me]` on the Qattah AND save the
//      receipt payments/{id}. Two people paying at the same moment are both kept, and
//      the person is never "paid" without a receipt (or the other way round). The rules
//      check the receipt is for exactly the amount `paid[me]` went up by.
//   4. tell the host

import Foundation

enum QattahPaymentError: LocalizedError {
    case closed
    case nothingToPay
    case moreThanDue(Money)

    var errorDescription: String? {
        switch self {
        case .closed: "This Qattah is closed. You have not been charged."
        case .nothingToPay: "There is nothing left to pay."
        case .moreThanDue(let due): "You only owe \(due.formatted())."
        }
    }
}

@MainActor
struct QattahPaymentService {
    let session: AppSession

    /// How long the pretend bank takes.
    var processingTime: Duration = .milliseconds(1500)

    private var store: DataStore { session.store }
    private func path(_ id: String) -> String { "\(FirestorePath.qattahs)/\(id)" }

    /// Pays `amount` into the Qattah as the signed-in user. Returns the saved receipt.
    @discardableResult
    func pay(_ amount: Money, into qattahId: String, method: PaymentRecord.Method) async throws -> PaymentRecord {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        let myId = me.id
        guard amount > .zero else { throw QattahPaymentError.nothingToPay }

        // 1. Check before "charging".
        guard let before = try await store.get(Qattah.self, at: path(qattahId)) else { throw DataStoreError.notFound }
        try Self.check(amount, by: myId, in: before)

        // 2. Pretend the bank is working.
        try await Task.sleep(for: processingTime)

        // 3. Only my own entry changes, checked again on the newest copy, saved together
        //    with the receipt.
        let record = PaymentRecord(id: store.newId(), payerId: myId, amount: amount, method: method,
                                   module: .qattah, groupId: qattahId, status: .succeeded)
        let receipt = BatchWrite(path: "\(FirestorePath.payments)/\(record.id)", value: record)
        let qattah = try await store.update(Qattah.self, at: path(qattahId), alsoCreating: receipt) { qattah in
            try Self.check(amount, by: myId, in: qattah)
            qattah.paid[myId] = (qattah.paid[myId] ?? .zero) + amount
            qattah.lastPaymentId = record.id
        }

        // 4. A notification that fails must not turn a finished payment into an error.
        if qattah.hostId != myId {
            try? await session.notifications.send(
                to: [qattah.hostId], kind: .paymentReceived, module: .qattah,
                title: "\(me.fullName) paid \(amount.formatted())", body: qattah.title,
                groupId: qattah.id, referenceId: record.id, from: myId)
        }
        session.analytics.log(.paymentCompleted, ["module": "qattah", "method": method.rawValue])
        return record
    }

    /// Open, and for a split: not more than what's still owed.
    nonisolated static func check(_ amount: Money, by userId: String, in qattah: Qattah) throws {
        guard qattah.status == .open else { throw QattahPaymentError.closed }
        if let share = qattah.shares[userId] {
            let due = share - (qattah.paid[userId] ?? .zero)
            guard due > .zero else { throw QattahPaymentError.nothingToPay }
            guard amount <= due else { throw QattahPaymentError.moreThanDue(due) }
        }
    }
}
