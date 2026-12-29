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
    case amountChanged(Money)
    case notJoined
    case tooMuch

    var errorDescription: String? {
        switch self {
        case .closed: "This Qattah is closed. You have not been charged."
        case .notJoined: "Accept the invitation first. You have not been charged."
        case .tooMuch: "The most you can pay at once is \(Qattah.maximum.formatted())."
        case .nothingToPay: "There is nothing left to pay."
        case .moreThanDue(let due): "You only owe \(due.formatted())."
        case .amountChanged(let due): "The amount is now \(due.formatted()). You have not been charged. Check it and try again."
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
    /// For a scanned receipt, `choice` is what they had: it's saved with the payment, so
    /// nobody can take a piece without paying, or pay for one somebody else just took.
    @discardableResult
    func pay(_ amount: Money, into qattahId: String, method: PaymentRecord.Method,
             for choice: [String: Int]? = nil) async throws -> PaymentRecord {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        let myId = me.id
        guard amount > .zero else { throw QattahPaymentError.nothingToPay }

        // 1. Check before "charging".
        guard var before = try await store.get(Qattah.self, at: path(qattahId)) else { throw DataStoreError.notFound }
        try Self.apply(amount, for: choice, by: myId, to: &before)

        // 2. Pretend the bank is working.
        try await Task.sleep(for: processingTime)

        // 3. Only my own entry changes, checked again on the newest copy, saved together
        //    with the receipt.
        let record = PaymentRecord(id: store.newId(), payerId: myId, amount: amount, method: method,
                                   module: .qattah, groupId: qattahId, status: .succeeded)
        let receipt = BatchWrite(path: "\(FirestorePath.payments)/\(record.id)", value: record)
        let qattah = try await store.update(Qattah.self, at: path(qattahId), alsoCreating: receipt) { qattah in
            try Self.apply(amount, for: choice, by: myId, to: &qattah)
            qattah.lastPaymentId = record.id
        }

        // 4. A notification that fails must not turn a finished payment into an error.
        if qattah.hostId != myId {
            try? await session.notifications.send(
                to: [qattah.hostId], kind: .paymentReceived, module: .qattah,
                title: "\(me.fullName) paid for \(qattah.title)", body: "They paid \(amount.formatted()).",
                groupId: qattah.id, referenceId: record.id, from: myId)
        }
        session.analytics.log(.paymentCompleted, ["module": "qattah", "method": method.rawValue])
        return record
    }

    /// Checks the payment and adds it to `paid`.
    nonisolated static func apply(_ amount: Money, for choice: [String: Int]?, by userId: String,
                                  to qattah: inout Qattah) throws {
        if qattah.isPicking {
            guard qattah.status == .open else { throw QattahPaymentError.closed }
            let due = try qattah.choose(choice ?? [:], by: userId)
            guard due > .zero else { throw QattahPaymentError.nothingToPay }
            guard due == amount else { throw QattahPaymentError.amountChanged(due) }
        } else {
            try check(amount, by: userId, in: qattah)
        }
        qattah.paid[userId] = (qattah.paid[userId] ?? .zero) + amount
    }

    /// Open, and for a split: not more than what's still owed.
    nonisolated static func check(_ amount: Money, by userId: String, in qattah: Qattah) throws {
        guard qattah.status == .open else { throw QattahPaymentError.closed }
        guard !qattah.invitedIds.contains(userId) else { throw QattahPaymentError.notJoined }
        guard amount <= Qattah.maximum else { throw QattahPaymentError.tooMuch }
        if let share = qattah.shares[userId] {
            let due = share - (qattah.paid[userId] ?? .zero)
            guard due > .zero else { throw QattahPaymentError.nothingToPay }
            guard amount <= due else { throw QattahPaymentError.moreThanDue(due) }
        }
    }
}
