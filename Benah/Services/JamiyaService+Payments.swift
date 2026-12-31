// JamiyaService+Payments.swift
// Recording payments, answering them, covering, forgiving, and moving on by date.
// No money moves here: people pay outside Benah and record it (see JamiyaLedger for the rules).

import Foundation

/// What the payer typed or attached.
struct PaymentDetails: Sendable {
    var method: JamiyaPayment.Method
    var reference: String = ""
    /// A small JPEG (see PaymentScreenshot).
    var screenshot: Data? = nil

    var cleanReference: String { reference.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// BenefitPay and bank transfers need both; cash needs neither.
    var isComplete: Bool { !method.needsProof || (!cleanReference.isEmpty && screenshot != nil) }
    var hasProof: Bool { !cleanReference.isEmpty || screenshot != nil }
}

/// What a payment sheet says when a save fails: plain words, never Firebase's own text.
enum JamiyaPaymentProblem {
    /// `what` finishes "Couldn't …", e.g. "send this".
    static func text(for error: Error, couldNot what: String) -> String {
        if let known = error as? JamiyaError, let text = known.errorDescription { return "\(text)." }
        let code = (error as NSError)
        // Refused (7): trying again on a better connection won't help, so don't blame the connection.
        if code.domain == "FIRFirestoreErrorDomain", code.code == 7 {
            return "Couldn't \(what). Benah didn't accept it, so nothing was saved. Try again later."
        }
        return "Couldn't \(what). Check your connection and try again."
    }
}

extension JamiyaService {
    /// Notifications with this reference open Money owed.
    static let moneyOwedReference = "moneyOwed"
    /// Notifications with this reference open one payment (to check it).
    nonisolated static func paymentReference(_ paymentId: String) -> String { "payment:\(paymentId)" }
    nonisolated static func paymentId(in reference: String?) -> String? {
        guard let reference, reference.hasPrefix("payment:") else { return nil }
        return String(reference.dropFirst("payment:".count))
    }

    // MARK: - Pay, repay, cover

    /// Records that I paid `memberId`'s contribution: my own (on time, late or as a debt),
    /// or someone else's, which covers them. The receiver then confirms it.
    func recordPayment(_ details: PaymentDetails, for memberId: String, round: Int, in jamiyaId: String) async throws {
        guard details.isComplete else { throw JamiyaError.proofNeeded }
        let myId = me.id
        let expected = try Self.receiver(of: memberId, round: round, payer: myId, in: try await latest(jamiyaId))
        let paymentId = store.newId()
        let sentAt = Date.now
        let edit: @Sendable (inout Jamiya) throws -> Void = { jamiya in
            // Checked again on the newest copy: someone may have paid or covered it meanwhile.
            guard try Self.receiver(of: memberId, round: round, payer: myId, in: jamiya) == expected,
                  let share = jamiya.ledger().share(round: round, member: memberId) else { throw JamiyaError.alreadyPaid }
            let kind: JamiyaPayment.Kind = memberId != myId ? .cover : (share.isDebt ? .repayment : .share)
            var payments = jamiya.payments ?? [:]
            payments[paymentId] = JamiyaPayment(id: paymentId, kind: kind, round: round, memberId: memberId,
                                                payerId: myId, receiverId: expected, method: details.method,
                                                sentAt: sentAt, hasProof: details.hasProof)
            jamiya.payments = payments
            jamiya.paymentEdited = paymentId
        }
        let jamiya: Jamiya
        if details.hasProof {
            let proof = JamiyaPaymentProof(id: paymentId, payerId: myId, receiverId: expected,
                                           reference: details.cleanReference,
                                           imageBase64: details.screenshot?.base64EncodedString())
            // One transaction: the payment is never saved without its proof.
            jamiya = try await store.update(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(jamiyaId)",
                                            alsoCreating: BatchWrite(path: FirestorePath.paymentProof(jamiyaId, paymentId), value: proof),
                                            edit)
        } else {
            jamiya = try await change(jamiyaId, edit)
        }
        let kind = jamiya.payments?[paymentId]?.kind
        let title = switch kind {
        case .repayment: "\(me.firstName) recorded a repayment"
        case .cover: "\(me.firstName) covered a payment"
        default: "\(me.firstName) recorded a payment"
        }
        await notify([expected], kind: .paymentReceived, title: title,
                     body: "Check that you received it · \(jamiya.name), round \(round)", jamiya: jamiya,
                     referenceId: Self.paymentReference(paymentId), event: .paymentToCheck)
    }

    /// The person owed says they got the money in cash, so whoever paid doesn't have to record it.
    /// It counts straight away: the receiver is the one who would confirm it.
    func receiveCash(_ share: JamiyaShare, in jamiyaId: String) async throws {
        let myId = me.id
        let id = store.newId()
        let jamiya = try await change(jamiyaId) { jamiya in
            // Checked again on the newest copy: they may have recorded it, or someone covered it.
            guard let now = jamiya.ledger().share(round: share.round, member: share.memberId) else { throw JamiyaError.notFound }
            guard now.waitingPayment == nil else { throw JamiyaError.paymentWaiting }
            guard jamiya.canReceiveCash(now, by: myId) else { throw JamiyaError.alreadyPaid }
            var payments = jamiya.payments ?? [:]
            payments[id] = JamiyaPayment(id: id, kind: now.isDebt ? .repayment : .share, round: now.round, memberId: now.memberId,
                                         payerId: now.memberId, receiverId: myId, method: .cash, status: .confirmed,
                                         sentAt: .now, answeredAt: .now, answeredBy: myId)
            jamiya.payments = payments
            jamiya.paymentEdited = id
        }
        await notify([share.memberId], kind: .paymentReceived,
                     title: "\(me.firstName) received your cash \(jamiya.payments?[id]?.kind == .repayment ? "repayment" : "payment")",
                     body: "\(jamiya.name), round \(share.round)", jamiya: jamiya, event: .paymentConfirmed)
        // It can be the last payment.
        await moveOnIfDue(jamiya)
    }

    /// Who the money goes to, or an error if this share can't be paid by `payer` now.
    nonisolated static func receiver(of memberId: String, round: Int, payer: String, in jamiya: Jamiya) throws -> String {
        guard let share = jamiya.ledger().share(round: round, member: memberId) else { throw JamiyaError.notReady }
        guard share.waitingPayment == nil else { throw JamiyaError.paymentWaiting }
        guard share.needsPayment else { throw JamiyaError.alreadyPaid }
        if memberId == payer { return share.creditorId }
        guard share.canBeCovered, payer != share.receiverId else { throw JamiyaError.alreadyPaid }
        guard !jamiya.needsToPay(payer) else { throw JamiyaError.payOwnFirst }
        return share.receiverId
    }

    // MARK: - Answer

    /// The receiver says whether the money arrived. (If they never do, the payer can report it
    /// and an admin answers: AdminService.decide.)
    func answerPayment(_ paymentId: String, received: Bool, in jamiyaId: String) async throws {
        let myId = me.id
        let jamiya = try await change(jamiyaId) { jamiya in
            guard var payment = jamiya.payments?[paymentId] else { throw JamiyaError.notFound }
            guard payment.status == .sent else { throw JamiyaError.requestClosed }
            guard jamiya.canAnswer(payment, by: myId) else { throw JamiyaError.notHost }
            payment.status = received ? .confirmed : .rejected
            payment.answeredAt = .now
            payment.answeredBy = myId
            jamiya.payments?[paymentId] = payment
            jamiya.paymentEdited = paymentId
        }
        guard let payment = jamiya.payments?[paymentId] else { return }
        let body = "\(jamiya.name), round \(payment.round)"
        if received {
            await notify([payment.payerId], kind: .paymentReceived,
                         title: "\(me.firstName) confirmed your \(payment.kind == .repayment ? "repayment" : "payment")",
                         body: body, jamiya: jamiya, event: .paymentConfirmed)
            if payment.kind == .cover {
                let payer = await firstName(of: payment.payerId)
                let receiver = await firstName(of: payment.receiverId)
                await notify([payment.memberId], kind: .reminder, title: "\(payer) covered your payment",
                             body: "You now owe \(payer) instead of \(receiver) · \(body)", jamiya: jamiya,
                             referenceId: Self.moneyOwedReference, includingMe: true, event: .debt)
            }
        } else {
            await notify([payment.payerId], kind: .paymentDue, title: "\(me.firstName) didn't receive your payment",
                         body: "Check it, then record it again · \(body)", jamiya: jamiya,
                         referenceId: payment.kind == .repayment ? Self.moneyOwedReference : nil,
                         event: .paymentNotReceived)
        }
        // The last answer can finish the Jam'iya.
        await moveOnIfDue(jamiya)
    }

    /// The reference and screenshot. Only the payer, the receiver and the host can read them,
    /// and the admin who took a report about the payment.
    func proof(of payment: JamiyaPayment, in jamiyaId: String) async throws -> JamiyaPaymentProof? {
        guard payment.hasProof else { return nil }
        return try await store.get(JamiyaPaymentProof.self, at: FirestorePath.paymentProof(jamiyaId, payment.id))
    }

    // MARK: - Debts

    /// The person owed lets the debt go.
    func forgive(_ share: JamiyaShare, in jamiyaId: String) async throws {
        let myId = me.id
        let id = store.newId()
        let jamiya = try await change(jamiyaId) { jamiya in
            guard let now = jamiya.ledger().share(round: share.round, member: share.memberId),
                  now.isOpenDebt, now.creditorId == myId else { throw JamiyaError.requestClosed }
            guard now.waitingPayment == nil else { throw JamiyaError.paymentWaiting }
            var payments = jamiya.payments ?? [:]
            payments[id] = JamiyaPayment(id: id, kind: .forgiven, round: share.round, memberId: share.memberId,
                                         payerId: share.memberId, receiverId: myId, method: .cash,
                                         status: .confirmed, sentAt: .now, answeredBy: myId)
            jamiya.payments = payments
            jamiya.paymentEdited = id
        }
        await notify([share.memberId], kind: .general, title: "\(me.firstName) forgave your debt",
                     body: "You're settled for round \(share.round) · \(jamiya.name)", jamiya: jamiya, event: .debt)
        await moveOnIfDue(jamiya)
    }

    /// False if it couldn't be sent.
    @discardableResult
    func remindDebt(_ share: JamiyaShare, in jamiya: Jamiya) async -> Bool {
        let text = await debtReminder(share, in: jamiya)
        return await notify([share.memberId], kind: .reminder, title: text.title, body: text.body, jamiya: jamiya,
                            referenceId: text.referenceId, event: text.event)
    }

    func debtReminder(_ share: JamiyaShare, in jamiya: Jamiya) async -> ReminderText {
        ReminderText(title: "Reminder: you still owe \(await firstName(of: share.creditorId))",
                     body: "\(jamiya.name), round \(share.round)", event: .debtReminder, referenceId: Self.moneyOwedReference)
    }

    // MARK: - Moving on by date

    /// Starts the next round on its date, and finishes the Jam'iya once the last round is
    /// settled or its 3 days are over. Runs from whichever member's app opens it first.
    func moveOnIfDue(_ current: Jamiya) async {
        guard current.isDueToMoveOn() else { return }
        let before = Captured(current)
        guard let jamiya = try? await change(current.id, { jamiya in
            before.value = jamiya
            guard jamiya.isDueToMoveOn() else { throw Skip() }
            let round = jamiya.roundDue()
            if jamiya.ledgerStart == nil { jamiya.ledgerStart = jamiya.currentRound }
            jamiya.currentRound = round
            if jamiya.isDueToFinish() { jamiya.status = .completed }
        }) else { return }

        if jamiya.currentRound > before.value.currentRound, jamiya.status == .active {
            let round = jamiya.currentRound
            await notify(jamiya.memberIds.filter { jamiya.needsToPay($0) }, kind: .paymentDue,
                         title: "\(jamiya.name): round \(round) has started",
                         body: "Pay \(jamiya.monthlyContribution.formatted()) by \(jamiya.dueDate(ofRound: round).benahDay).",
                         jamiya: jamiya, includingMe: true, event: .roundStarted)
            // Whoever receives this round doesn't pay it, so they get their own text (like round 1).
            if let receiver = jamiya.recipient(ofRound: round) {
                await notify([receiver], kind: .general,
                             title: "\(jamiya.name): it's your turn to receive",
                             body: "You receive round \(round), so you don't pay this month. Confirm each payment when it arrives.",
                             jamiya: jamiya, includingMe: true, event: .roundStarted)
            }
        }
        // Debts that this round cancelled out: tell both people.
        for share in jamiya.ledger().shares where share.round > before.value.currentRound {
            guard case .cancelled(let other) = share.state, other < share.round else { continue }
            let body = "Rounds \(other) and \(share.round) cancel each other · \(jamiya.name)"
            for (person, partner) in [(share.memberId, share.creditorId), (share.creditorId, share.memberId)] {
                await notify([person], kind: .general, title: "Your debt with \(await firstName(of: partner)) cancelled out",
                             body: body, jamiya: jamiya, includingMe: true, event: .debt)
            }
        }
        if jamiya.status == .completed {
            let ledger = jamiya.ledger()
            let text = !ledger.debtsToReceivers.isEmpty ? "Every round is done, but some money is still owed."
                : !ledger.unanswered.isEmpty ? "Every round is done, but a payment isn't confirmed yet."
                : "Every member has received their payout."
            await notify(jamiya.memberIds, kind: .general, title: "\(jamiya.name) is complete",
                         body: text,
                         jamiya: jamiya, includingMe: true, event: .completed)
        }
    }

    // MARK: - Automatic notices

    /// Late (each of the 3 days), "you now owe", weekly debt reminders, and reminding receivers to
    /// answer. Each is claimed in a transaction first, so only one phone sends it.
    func sendPaymentNotices(_ current: Jamiya) async {
        await sendRoundNotice(current)
        await sendWeeklyDebtReminders(current)
        await remindToAnswer(current)
    }

    private func sendRoundNotice(_ current: Jamiya) async {
        guard let key = current.newPaymentNoticeKey() else { return }
        guard let jamiya = try? await change(current.id, { jamiya in
            guard jamiya.newPaymentNoticeKey() == key else { throw Skip() }
            jamiya.noticeKey = key
            // The debts just announced aren't repeated by this week's reminder.
            if key.hasSuffix("owed") { jamiya.debtNoticeWeek = Self.week() }
        }) else { return }
        let round = jamiya.currentRound
        for share in jamiya.ledger().shares(inRound: round) {
            switch share.state {
            case .late(let daysLeft):
                await notify([share.memberId], kind: .reminder, title: "Your payment is late",
                             body: "\(daysLeft) day\(daysLeft == 1 ? "" : "s") left before it becomes a debt · \(jamiya.name), round \(round)",
                             jamiya: jamiya, includingMe: true, event: .paymentLate)
            case .owed where share.coveredBy == nil:
                await notify([share.memberId], kind: .reminder, title: "You now owe \(await firstName(of: share.creditorId))",
                             body: "You missed round \(round) in \(jamiya.name)", jamiya: jamiya,
                             referenceId: Self.moneyOwedReference, includingMe: true, event: .debt)
                await notify([share.creditorId], kind: .general, title: "\(await firstName(of: share.memberId)) now owes you",
                             body: "They missed round \(round) in \(jamiya.name)", jamiya: jamiya,
                             referenceId: Self.moneyOwedReference, includingMe: true, event: .debt)
            default: break
            }
        }
    }

    private func sendWeeklyDebtReminders(_ current: Jamiya) async {
        let week = Self.week()
        func due(_ jamiya: Jamiya) -> [JamiyaShare] {
            (jamiya.debtNoticeWeek ?? 0) >= week ? [] : jamiya.ledger().openDebts.filter(\.needsPayment)
        }
        guard !due(current).isEmpty else { return }
        guard let jamiya = try? await change(current.id, { jamiya in
            guard (jamiya.debtNoticeWeek ?? 0) < week else { throw Skip() }
            jamiya.debtNoticeWeek = week
        }) else { return }
        for share in jamiya.ledger().openDebts where share.needsPayment {
            await notify([share.memberId], kind: .reminder,
                         title: "Reminder: you still owe \(await firstName(of: share.creditorId))",
                         body: "\(jamiya.name), round \(share.round)", jamiya: jamiya,
                         referenceId: Self.moneyOwedReference, includingMe: true, event: .weeklyDebtReminder)
        }
    }

    /// Whoever was paid and hasn't answered: once a day for the first 3 days.
    private func remindToAnswer(_ current: Jamiya) async {
        guard !current.answerRemindersDue().isEmpty else { return }
        let claimed = Captured<[String: Int]>([:])
        guard let jamiya = try? await change(current.id, { jamiya in
            let due = jamiya.answerRemindersDue()
            guard !due.isEmpty else { throw Skip() }
            claimed.value = due
            // Answered payments don't need theirs any more.
            let sent = (jamiya.answerReminders ?? [:]).filter { jamiya.payments?[$0.key]?.status == .sent }
            jamiya.answerReminders = sent.merging(due) { $1 }
        }) else { return }
        for id in claimed.value.keys.sorted() {
            guard let payment = jamiya.payments?[id] else { continue }
            await notify([payment.receiverId], kind: .reminder,
                         title: "\(await firstName(of: payment.payerId)) is waiting for your answer",
                         body: "Check that you received the payment · \(jamiya.name), round \(payment.round)",
                         jamiya: jamiya, referenceId: Self.paymentReference(id), includingMe: true, event: .paymentToCheck)
        }
    }

    /// Counts 7-day blocks, so reminders go out once in each.
    nonisolated static func week(now: Date = .now) -> Int { Int(now.timeIntervalSince1970 / (7 * 24 * 3600)) }

    private func firstName(of userId: String) async -> String {
        await name(of: userId).split(separator: " ").first.map(String.init) ?? "A member"
    }
}

extension Jamiya {
    /// Which late or debt notice this round is at: "2.late.3" … "2.late.1", then "2.owed".
    func paymentNoticeKey(now: Date = .now) -> String? {
        guard status == .active else { return nil }
        let shares = ledger(now: now).shares(inRound: currentRound)
        if shares.contains(where: { $0.state == .owed && $0.coveredBy == nil }) { return "\(currentRound).owed" }
        for share in shares {
            if case .late(let daysLeft) = share.state { return "\(currentRound).late.\(daysLeft)" }
        }
        return nil
    }

    /// The same, only when it comes after the last one sent. Two phones whose clocks differ a
    /// little around midnight would otherwise keep taking turns to send "2 days" and "1 day left".
    func newPaymentNoticeKey(now: Date = .now) -> String? {
        guard let key = paymentNoticeKey(now: now) else { return nil }
        guard let noticeKey else { return key }
        return Self.noticeOrder(noticeKey).lexicographicallyPrecedes(Self.noticeOrder(key)) ? key : nil
    }

    /// "2.late.3" → [2, -3], "2.late.1" → [2, -1], "2.owed" → [2, 0]
    private static func noticeOrder(_ key: String) -> [Int] {
        let parts = key.split(separator: ".")
        return [parts.first.flatMap { Int($0) } ?? 0, parts.count == 3 ? -(Int(parts[2]) ?? 0) : 0]
    }

    /// Something for `sendAutomaticNotices` to send now. False again once it's sent.
    func hasNoticesToSend(now: Date = .now) -> Bool {
        guard status != .waiting else { return false }
        if newPaymentNoticeKey(now: now) != nil || !answerRemindersDue(now: now).isEmpty { return true }
        if (debtNoticeWeek ?? 0) < JamiyaService.week(now: now), ledger(now: now).openDebts.contains(where: \.needsPayment) { return true }
        switch noticeDue(now: now) {
        case .missed where lateNoticeRound != currentRound,
             .dueTomorrow where remindedRound != currentRound:
            return joinedIds.contains { needsToPay($0, now: now) }
        default: return false
        }
    }
}

/// What a "Remind" says.
struct ReminderText {
    let title: String
    let body: String
    let event: JamiyaEvent
    var referenceId: String? = nil
}

extension AppNotification {
    static func reminder(_ text: ReminderText, id: String, in jamiya: Jamiya, from senderId: String) -> AppNotification {
        AppNotification(id: id, kind: .reminder, module: .jamiya, title: text.title, body: text.body, groupId: jamiya.id,
                        referenceId: text.referenceId, fromUserId: senderId, event: text.event.rawValue)
    }
}
