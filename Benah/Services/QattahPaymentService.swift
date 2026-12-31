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
    case hostCannotRecord
    case alreadyWaiting
    case proofNeeded
    case notHost
    case alreadyAnswered
    case notJoined
    case left
    case tooMuch
    case memberRecorded
    case memberChanged

    var errorDescription: String? {
        switch self {
        case .closed: "This Qattah is closed. You have not been charged."
        case .notJoined: "Accept the invitation first. You have not been charged."
        case .left: "You left this collection. You have not been charged."
        case .tooMuch: "The most you can pay at once is \(Qattah.maximum.formatted())."
        case .nothingToPay: "There is nothing left to pay."
        case .moreThanDue(let due): "You only owe \(due.formatted())."
        case .amountChanged(let due): "The amount is now \(due.formatted()). You have not been charged. Check it and try again."
        case .hostCannotRecord: "You organise this one, so there is nobody to confirm your payment."
        case .alreadyWaiting: "You already recorded a payment. Wait for the host to answer it."
        case .proofNeeded: "Add the reference number and a screenshot, or choose cash."
        case .notHost: "Only the host can answer a payment."
        case .alreadyAnswered: "This payment was already answered."
        case .memberRecorded: "They recorded a payment themselves. Check that one instead."
        case .memberChanged: "What they owe has changed, so they weren't marked as paid. Check it and try again."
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
             for choice: [String: Int]? = nil,
             reference: String? = nil, screenshotBase64: String? = nil) async throws -> PaymentRecord {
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
                                   module: .qattah, groupId: qattahId, status: .succeeded,
                                   reference: reference, screenshotBase64: screenshotBase64)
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
        Task { await SpendingLimitAlert.check(session: session) }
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
        guard !qattah.hasLeft(userId) else { throw QattahPaymentError.left }
        guard amount <= Qattah.maximum else { throw QattahPaymentError.tooMuch }
        if let share = qattah.shares[userId] {
            let due = share - (qattah.paid[userId] ?? .zero)
            guard due > .zero else { throw QattahPaymentError.nothingToPay }
            guard amount <= due else { throw QattahPaymentError.moreThanDue(due) }
        }
    }
}


// MARK: - Payments the host checks (equal, custom, target, flexible)

extension QattahPaymentService {
    /// Notifications with this reference open one payment (to check it).
    nonisolated static func paymentReference(_ paymentId: String) -> String { "payment:\(paymentId)" }

    /// A member records a payment they made outside Benah. It waits for the host: it only
    /// counts (`paid` goes up) when the host says they received it. BenefitPay and bank
    /// transfers need the reference and a screenshot; they are saved in the same transaction.
    @discardableResult
    /// For a scanned receipt, `choice` is what they had: it is saved with the payment (so nobody
    /// else can take those pieces), and the amount must be exactly what it comes to.
    func send(_ amount: Money, into qattahId: String, method: PaymentRecord.Method,
              for choice: [String: Int]? = nil,
              reference: String?, screenshotBase64: String?) async throws -> QattahPayment {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        let myId = me.id
        let cleanReference = (reference ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if method != .cash && (cleanReference.isEmpty || screenshotBase64 == nil) { throw QattahPaymentError.proofNeeded }
        let hasProof = !cleanReference.isEmpty || screenshotBase64 != nil

        guard var before = try await store.get(Qattah.self, at: path(qattahId)) else { throw DataStoreError.notFound }
        try Self.prepareSend(amount, for: choice, by: myId, in: &before)

        let payment = QattahPayment(id: store.newId(), payerId: myId, amount: amount, method: method,
                                    sentAt: .now, hasProof: hasProof)
        // Checked again on the newest copy: it may have closed, or another payment was sent.
        let edit: @Sendable (inout Qattah) throws -> Void = { qattah in
            try Self.prepareSend(amount, for: choice, by: myId, in: &qattah)
            var all = qattah.payments ?? [:]
            all[payment.id] = payment
            qattah.payments = all
            qattah.paymentEdited = payment.id
        }
        let updated: Qattah
        if hasProof {
            let proof = QattahPaymentProof(id: payment.id, payerId: myId, reference: cleanReference,
                                           imageBase64: screenshotBase64)
            // One transaction: the payment is never saved without its proof.
            updated = try await store.update(
                Qattah.self, at: path(qattahId),
                alsoCreating: BatchWrite(path: FirestorePath.qattahPaymentProof(qattahId, payment.id), value: proof),
                edit)
        } else {
            updated = try await store.update(Qattah.self, at: path(qattahId), edit)
        }

        // A notification that fails must not turn a saved payment into an error. No amounts in it.
        try? await session.notifications.send(
            to: [updated.hostId], kind: .paymentReceived, module: .qattah,
            title: "\(me.fullName) recorded a payment",
            body: "Check that you received it · \(updated.title)",
            groupId: updated.id, referenceId: Self.paymentReference(payment.id), from: myId)
        session.analytics.log(.paymentCompleted, ["module": "qattah", "method": method.rawValue])
        return payment
    }

    /// The host says whether the money arrived. "Received" raises that member's `paid` and saves
    /// their receipt (shown in their Payment history) in the same transaction. "Not received"
    /// only saves the answer, and the member can record it again.
    func answer(_ paymentId: String, received: Bool, in qattahId: String) async throws {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        let hostId = me.id
        guard let current = try await store.get(Qattah.self, at: path(qattahId)),
              let payment = current.payments?[paymentId] else { throw DataStoreError.notFound }
        guard current.hostId == hostId else { throw QattahPaymentError.notHost }
        guard payment.status == .sent else { throw QattahPaymentError.alreadyAnswered }

        let edit: @Sendable (inout Qattah) throws -> Void = { qattah in
            guard qattah.hostId == hostId else { throw QattahPaymentError.notHost }
            guard var p = qattah.payments?[paymentId], p.status == .sent else { throw QattahPaymentError.alreadyAnswered }
            p.status = received ? .confirmed : .rejected
            p.answeredAt = .now
            p.answeredBy = hostId
            qattah.payments?[paymentId] = p
            qattah.paymentEdited = paymentId
            if received {
                let have = qattah.paid[p.payerId] ?? .zero
                if let share = qattah.shares[p.payerId], have + p.amount > share {
                    throw QattahPaymentError.moreThanDue(share - have)
                }
                qattah.paid[p.payerId] = have + p.amount
                qattah.lastPaymentId = paymentId
            }
        }

        let updated: Qattah
        if received {
            // The receipt keeps the reference and screenshot, so Payment history still has them.
            var proof: QattahPaymentProof?
            if payment.hasProof { proof = try? await self.proof(of: payment, in: qattahId) }
            let receipt = PaymentRecord(id: paymentId, payerId: payment.payerId, amount: payment.amount,
                                        method: payment.method, module: .qattah, groupId: qattahId,
                                        status: .succeeded, recordedBy: hostId,
                                        reference: proof?.reference, screenshotBase64: proof?.imageBase64)
            updated = try await store.update(Qattah.self, at: path(qattahId),
                                             alsoCreating: BatchWrite(path: "\(FirestorePath.payments)/\(paymentId)", value: receipt),
                                             edit)
        } else {
            updated = try await store.update(Qattah.self, at: path(qattahId), edit)
        }

        if received {
            try? await session.notifications.send(
                to: [payment.payerId], kind: .paymentReceived, module: .qattah,
                title: "\(me.firstName) confirmed your payment", body: updated.title,
                groupId: updated.id, referenceId: Self.paymentReference(paymentId), from: hostId)
        } else {
            try? await session.notifications.send(
                to: [payment.payerId], kind: .paymentDue, module: .qattah,
                title: "\(me.firstName) didn't receive your payment",
                body: "Check it, then record it again · \(updated.title)",
                groupId: updated.id, referenceId: Self.paymentReference(paymentId), from: hostId)
        }
    }

    /// Host: a member paid outside the app (cash). Their `paid` and their cash receipt are saved
    /// in ONE transaction, so nobody is "paid" without a receipt. `amount` is what the host saw
    /// they owe: checked again on the newest copy, so it never replaces a payment made meanwhile.
    func markPaid(_ userId: String, amount: Money, in qattahId: String) async throws {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        let hostId = me.id
        let record = PaymentRecord(id: store.newId(), payerId: userId, amount: amount, method: .cash,
                                   module: .qattah, groupId: qattahId, status: .succeeded, recordedBy: hostId)
        let receipt = BatchWrite(path: "\(FirestorePath.payments)/\(record.id)", value: record)
        let qattah = try await store.update(Qattah.self, at: path(qattahId), alsoCreating: receipt) { qattah in
            try Self.applyCash(amount, from: userId, by: hostId, to: &qattah)
            qattah.lastPaymentId = record.id
        }
        try? await session.notifications.send(
            to: [userId], kind: .paymentReceived, module: .qattah,
            title: "\(me.fullName) marked you as paid in \(qattah.title)",
            body: "You gave \(amount.formatted()) in cash.",
            groupId: qattah.id, referenceId: record.id, from: hostId)
    }

    /// Adds cash the host received to what a member of a split paid: exactly what they still owe.
    nonisolated static func applyCash(_ amount: Money, from userId: String, by hostId: String,
                                      to qattah: inout Qattah) throws {
        guard qattah.hostId == hostId, userId != hostId else { throw QattahPaymentError.notHost }
        guard qattah.waitingPayment(of: userId) == nil else { throw QattahPaymentError.memberRecorded }
        // On a receipt people pay for their own items.
        guard qattah.status == .open, !qattah.isPicking, amount > .zero, let share = qattah.shares[userId],
              share - (qattah.paid[userId] ?? .zero) == amount else { throw QattahPaymentError.memberChanged }
        qattah.paid[userId] = share
    }

    /// The reference and screenshot. Only the payer and the host can read them.
    func proof(of payment: QattahPayment, in qattahId: String) async throws -> QattahPaymentProof? {
        guard payment.hasProof else { return nil }
        return try await store.get(QattahPaymentProof.self, at: FirestorePath.qattahPaymentProof(qattahId, payment.id))
    }

    /// Checks a payment before it is recorded. On a receipt it also saves what the member chose
    /// (`picks` and `shares`), and the amount must be exactly what that choice still costs.
    nonisolated static func prepareSend(_ amount: Money, for choice: [String: Int]?, by userId: String,
                                        in qattah: inout Qattah) throws {
        guard qattah.isPicking else { return try checkSend(amount, by: userId, in: qattah) }
        guard qattah.status == .open else { throw QattahPaymentError.closed }
        guard userId != qattah.hostId else { throw QattahPaymentError.hostCannotRecord }
        guard !qattah.invitedIds.contains(userId) else { throw QattahPaymentError.notJoined }
        guard qattah.waitingPayment(of: userId) == nil else { throw QattahPaymentError.alreadyWaiting }
        let due = try qattah.choose(choice ?? [:], by: userId)
        guard due > .zero else { throw QattahPaymentError.nothingToPay }
        guard due == amount else { throw QattahPaymentError.amountChanged(due) }
    }

    /// Open, a split or collection (not a receipt), not the host, nothing waiting already, and
    /// for a split not more than what is still owed.
    nonisolated static func checkSend(_ amount: Money, by userId: String, in qattah: Qattah) throws {
        guard amount > .zero else { throw QattahPaymentError.nothingToPay }
        guard qattah.status == .open else { throw QattahPaymentError.closed }
        guard userId != qattah.hostId else { throw QattahPaymentError.hostCannotRecord }
        guard !qattah.invitedIds.contains(userId) else { throw QattahPaymentError.notJoined }
        guard !qattah.hasLeft(userId) else { throw QattahPaymentError.left }
        guard qattah.waitingPayment(of: userId) == nil else { throw QattahPaymentError.alreadyWaiting }
        guard amount <= Qattah.maximum else { throw QattahPaymentError.moreThanDue(Qattah.maximum) }
        if let share = qattah.shares[userId] {
            let due = share - (qattah.paid[userId] ?? .zero)
            guard due > .zero else { throw QattahPaymentError.nothingToPay }
            guard amount <= due else { throw QattahPaymentError.moreThanDue(due) }
        }
    }
}
