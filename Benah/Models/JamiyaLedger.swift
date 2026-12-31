// JamiyaLedger.swift
// Who has paid whom in a Jam'iya, and who still owes money.
//
// 📘 Learning note: debts are worked out, not saved
// The Jam'iya only stores what people did: payments sent, confirmed or rejected, and debts
// forgiven (Jamiya.payments). Everything else follows from those and today's date, so it is
// calculated here each time: late, owed, covered, cancelled out. Two phones can never
// disagree, and a late payment becomes a debt exactly when its 3 days end, with no server.
//
// The rules
// • Each round, every member except the receiver owes the receiver one full contribution.
// • It counts as paid only once the receiver confirms it. They are reminded for 3 days.
//   The payer can report it as soon as it's sent, and Benah's team decides. Until it's answered
//   it's never late or a debt, also once the Jam'iya is completed.
// • A wrong answer can be reported too: the admin who takes the report can change "didn't receive"
//   to received, or a payment its receiver confirmed by mistake to not paid. Once, and only while
//   nothing newer was recorded for the same share.
// • After the due day there are 3 more days. Then it's a debt to the receiver.
// • Anyone may cover a late payment: the late member then owes them instead.
// • Two opposite debts between the same two people cancel out.

import Foundation

/// One payment recorded in a Jam'iya. The money itself moves outside Benah.
/// The reference and screenshot are kept apart (JamiyaPaymentProof), because only the payer,
/// the receiver and the host may see them (and the admin who took a report about the payment).
struct JamiyaPayment: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// My own contribution, on time or within the 3 days.
        case share
        /// Paying back a debt.
        case repayment
        /// Paying a late member's contribution for them.
        case cover
        /// Not a payment: the person owed let the debt go.
        case forgiven
    }
    enum Method: String, Codable, CaseIterable, Sendable {
        case benefitPay, bankTransfer, cash

        var title: String {
            switch self {
            case .benefitPay: "BenefitPay"
            case .bankTransfer: "Bank transfer"
            case .cash: "Cash"
            }
        }
        /// A reference and a screenshot are required, except for cash.
        var needsProof: Bool { self != .cash }
    }
    enum Status: String, Codable, Sendable { case sent, confirmed, rejected }

    var id: String
    var kind: Kind
    var round: Int
    /// Whose contribution this is about.
    var memberId: String
    /// Who sent the money (someone else when it's a cover).
    var payerId: String
    /// Who got the money and confirms it.
    var receiverId: String
    var method: Method
    var status: Status = .sent
    var sentAt: Date
    var answeredAt: Date? = nil
    /// The receiver, or an admin (the host too, in payments from before Benah's team decided).
    var answeredBy: String? = nil
    /// A reference or screenshot was saved with it.
    var hasProof: Bool = false
}

/// jamiyas/{id}/paymentProofs/{paymentId}: readable only by the payer, the receiver and the host,
/// and by the admin who took an open report about it.
struct JamiyaPaymentProof: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var payerId: String
    var receiverId: String
    var reference: String
    /// A small JPEG as base64 text (a Firestore document holds up to 1 MB).
    var imageBase64: String?
    var createdAt: Date = .now
}

/// One member's contribution in one round.
struct JamiyaShare: Identifiable, Hashable, Sendable {
    /// What tapping it opens: a payment (to check, or to look at), or a debt of mine.
    /// (Remind, Paid cash and Cover are behind the row: see MemberActionsRow.)
    enum Action: Equatable, Sendable { case payment(JamiyaPayment), debt }

    enum State: Hashable, Sendable {
        case unpaid
        /// Past the due day, `daysLeft` days before it becomes a debt.
        case late(daysLeft: Int)
        /// Sent, not answered yet.
        case waiting(JamiyaPayment)
        case paid
        case forgiven
        /// Settled against the opposite debt from another round.
        case cancelled(round: Int)
        case owed
    }

    let round: Int
    let memberId: String
    /// Whose turn it was.
    let receiverId: String
    /// Who the member owes: the receiver, or whoever covered it.
    var creditorId: String
    var coveredBy: String?
    var isDebt: Bool
    var state: State
    /// The last answer was "I didn't receive it", and nothing was sent since.
    var rejected: JamiyaPayment?
    /// The same, whoever sent it: the member, or someone covering them.
    var refused: JamiyaPayment?
    /// The confirmed payment that settled it. Nil for a round marked as paid before payments were recorded.
    var paidBy: JamiyaPayment?
    /// The confirmed payment of whoever covered it. For the round it's paid: the receiver has the
    /// money. What the member owes the person who covered is between those two (`state`).
    var cover: JamiyaPayment?

    var id: String { "\(round)-\(memberId)" }

    /// The member has nothing left to do or pay for this share.
    var isClosed: Bool {
        switch state {
        case .paid, .forgiven, .cancelled: true
        default: false
        }
    }
    /// The receiver isn't waiting for this money any more.
    var isSettledForReceiver: Bool { isClosed || coveredBy != nil }
    var waitingPayment: JamiyaPayment? {
        if case .waiting(let payment) = state { payment } else { nil }
    }
    /// The member still has to pay (nothing sent, or it was rejected).
    var needsPayment: Bool { !isClosed && waitingPayment == nil }
    /// A debt that isn't settled yet, even if a repayment is waiting for an answer.
    var isOpenDebt: Bool { isDebt && !isClosed }
    /// Someone else can pay it for them.
    var canBeCovered: Bool {
        guard coveredBy == nil else { return false }
        switch state {
        case .late, .owed: return true
        default: return false
        }
    }
    /// Anyone can cover it but the late member and whoever receives that round.
    func canBeCovered(by userId: String?) -> Bool {
        guard let userId else { return false }
        return canBeCovered && memberId != userId && receiverId != userId
    }
    /// Why two opposite debts cancelled out: "Abbas owed Noor the same". Always one debt against
    /// one other of the same amount (cancelOpposites), so the person owed here owed the member there.
    func owedTheSame(me: String?, name: (String) -> String) -> String {
        func first(_ id: String) -> String { name(id).split(separator: " ").first.map(String.init) ?? name(id) }
        let sameFirst = first(creditorId) == first(memberId)
        func text(_ id: String) -> String { id == me ? "you" : sameFirst && creditorId != me && memberId != me ? name(id) : first(id) }
        let subject = creditorId == me ? "You" : text(creditorId)
        return "\(subject) owed \(text(memberId)) the same"
    }
    /// The receiver got this money: from the member, from whoever covered it, or by not paying the
    /// same amount back. Not when it's still owed, or was forgiven.
    var reachedReceiver: Bool {
        if coveredBy != nil { return true }
        switch state {
        case .paid, .cancelled: return true
        default: return false
        }
    }
}

extension [JamiyaShare] {
    /// Who still has to pay first, then payments waiting for an answer, then the settled ones.
    /// Inside each group the order stays the same.
    var unpaidFirst: [JamiyaShare] {
        func isUnpaid(_ share: JamiyaShare) -> Bool { !share.isSettledForReceiver && share.needsPayment }
        return filter(isUnpaid) + filter { !isUnpaid($0) && !$0.isSettledForReceiver } + filter(\.isSettledForReceiver)
    }
}

struct JamiyaLedger: Sendable {
    let shares: [JamiyaShare]

    func share(round: Int, member: String) -> JamiyaShare? {
        shares.first { $0.round == round && $0.memberId == member }
    }
    func shares(inRound round: Int) -> [JamiyaShare] { shares.filter { $0.round == round } }
    var openDebts: [JamiyaShare] { shares.filter(\.isOpenDebt) }
    /// Sent in time, and the receiver hasn't answered: not a debt, and not paid either.
    var unanswered: [JamiyaShare] { shares.filter { !$0.isDebt && $0.waitingPayment != nil } }
    /// Without the ones someone covered: those rounds are paid.
    var debtsToReceivers: [JamiyaShare] { openDebts.filter { $0.coveredBy == nil } }
    func debts(of userId: String) -> [JamiyaShare] { openDebts.filter { $0.memberId == userId } }
    func debts(owedTo userId: String) -> [JamiyaShare] { openDebts.filter { $0.creditorId == userId } }
}

extension Jamiya {
    /// Days to pay after the due day, before it becomes a debt.
    static let graceDays = 3
    /// The receiver is reminded on each of these days. After them the payer sees how long it has waited.
    static let answerDays = 3

    /// The end (23:59:59 Bahrain) of the last extra day.
    func graceEnd(ofRound round: Int) -> Date {
        let due = dueDate(ofRound: round)
        return BenahTime.calendar.date(byAdding: .day, value: Self.graceDays, to: due) ?? due
    }

    /// Everything paid and owed up to the current round.
    func ledger(now: Date = .now) -> JamiyaLedger {
        // A Jam'iya that finished before payments were recorded has nothing to show.
        guard status != .waiting, currentRound > 0, !(status == .completed && ledgerStart == nil) else {
            return JamiyaLedger(shares: [])
        }
        let first = ledgerStart ?? currentRound
        let byShare = Dictionary(grouping: (payments ?? [:]).values) { "\($0.round)-\($0.memberId)" }
            .mapValues { $0.sorted { ($0.sentAt, $0.id) < ($1.sentAt, $1.id) } }
        var shares: [JamiyaShare] = []
        for round in first...max(first, currentRound) {
            let receiver = recipient(ofRound: round) ?? ""
            for member in memberIds where member != receiver && !(invitedIds ?? []).contains(member) {
                shares.append(share(round: round, member: member, receiver: receiver, isFirst: round == first,
                                    payments: byShare["\(round)-\(member)"] ?? [], now: now))
            }
        }
        cancelOpposites(in: &shares)
        return JamiyaLedger(shares: shares)
    }

    private func share(round: Int, member: String, receiver: String, isFirst: Bool,
                       payments: [JamiyaPayment], now: Date) -> JamiyaShare {
        let cover = payments.first { $0.kind == .cover && $0.status == .confirmed }
        let creditor = cover?.payerId ?? receiver
        let end = graceEnd(ofRound: round)
        // Sent in time and not answered: the receiver's silence never makes it a debt.
        let sentInTime = payments.last { $0.status == .sent }?.kind == .share
        var share = JamiyaShare(round: round, memberId: member, receiverId: receiver, creditorId: creditor,
                                coveredBy: cover?.payerId, isDebt: cover != nil || now > end && !sentInTime, state: .unpaid, cover: cover)
        // Rounds paid before payments were confirmed: the old "paid" mark still counts.
        if isFirst, paidThisRound[member] == true {
            share.state = .paid
            return share
        }
        let toCreditor = payments.filter { $0.kind != .cover && $0.receiverId == creditor && $0.status == .confirmed }
        if toCreditor.contains(where: { $0.kind == .forgiven }) {
            share.state = .forgiven
        } else if !toCreditor.isEmpty {
            share.state = .paid
            share.paidBy = toCreditor.last
        } else if let waiting = payments.last(where: { $0.status == .sent }) {
            share.state = .waiting(waiting)
        } else {
            if let last = payments.last, last.status == .rejected {
                share.refused = last
                if last.payerId == member { share.rejected = last }
            }
            if share.isDebt {
                share.state = .owed
            } else if now > dueDate(ofRound: round) {
                share.state = .late(daysLeft: BenahTime.days(from: now, to: end) + 1)
            }
        }
        return share
    }

    /// A owes B from one round and B owes A in another: neither pays. Oldest first.
    /// A payment waiting for its answer keeps its share out of this until it's answered.
    private func cancelOpposites(in shares: inout [JamiyaShare]) {
        for later in shares.indices where shares[later].needsPayment {
            guard let earlier = shares.indices.first(where: { index in
                index < later && shares[index].needsPayment
                    && shares[index].memberId == shares[later].creditorId
                    && shares[index].creditorId == shares[later].memberId
                    && (shares[index].isDebt || shares[later].isDebt)
            }) else { continue }
            shares[earlier].state = .cancelled(round: shares[later].round)
            shares[later].state = .cancelled(round: shares[earlier].round)
        }
    }

    // MARK: - This round, for one member

    func currentShare(of userId: String, now: Date = .now) -> JamiyaShare? {
        ledger(now: now).share(round: currentRound, member: userId)
    }

    /// I receive this round, so I don't pay in it.
    func isReceiving(_ userId: String) -> Bool { status == .active && recipient(ofRound: currentRound) == userId }

    /// This round's contribution is settled: confirmed, covered or cancelled out.
    func hasPaid(_ userId: String) -> Bool {
        currentShare(of: userId)?.isSettledForReceiver ?? (paidThisRound[userId] == true)
    }

    /// I still have to pay this round (not while a payment is waiting for its answer, and not
    /// once someone covered it: then I owe them, see CoverDebts).
    func needsToPay(_ userId: String, now: Date = .now) -> Bool {
        guard status == .active, let share = currentShare(of: userId, now: now) else { return false }
        return share.needsPayment && share.coveredBy == nil
    }

    /// How many payments this round needs, and how many are settled.
    var roundProgress: (done: Int, total: Int) {
        let shares = ledger().shares(inRound: currentRound)
        return (shares.filter(\.isSettledForReceiver).count, shares.count)
    }

    /// "paid", or "settled" once a payment of this round was forgiven or cancelled out instead.
    func roundWord(now: Date = .now) -> String {
        ledger(now: now).shares(inRound: currentRound).contains { share in
            guard share.coveredBy == nil else { return false }
            switch share.state {
            case .cancelled, .forgiven: return true
            default: return false
            }
        } ? "settled" : "paid"
    }

    /// All the payouts so far, without the contributions that never reached the receiver.
    /// (A payout counts the receiver's own contribution, as it does everywhere in the app.)
    func totalPaidOut(now: Date = .now) -> Money {
        let missing = ledger(now: now).shares.filter { !$0.reachedReceiver }.count
        return payout * memberCount - monthlyContribution * missing
    }
    /// The same for one round.
    func paidOut(inRound round: Int, now: Date = .now) -> Money {
        payout - monthlyContribution * ledger(now: now).shares(inRound: round).filter { !$0.reachedReceiver }.count
    }

    // MARK: - Rounds that are over

    func isOver(round: Int) -> Bool { status == .completed || status == .active && round < currentRound }
    /// False for rounds from before payments were recorded: there is nothing to show.
    func hasRecord(ofRound round: Int, now: Date = .now) -> Bool { !ledger(now: now).shares(inRound: round).isEmpty }
    /// Debts from a round that its receiver is still waiting for, unconfirmed repayments included.
    /// `person`: without the ones they owe or are owed (the finished page lists those).
    func unpaidCount(inRound round: Int, notCounting person: String? = nil, now: Date = .now) -> Int {
        ledger(now: now).debtsToReceivers.filter { $0.round == round && $0.memberId != person && $0.creditorId != person }.count
    }
    /// Payments of a round that only wait for its receiver to confirm them.
    func unansweredCount(inRound round: Int, now: Date = .now) -> Int { ledger(now: now).unanswered.filter { $0.round == round }.count }

    /// What tapping this payment opens for one person, or nil when there is nothing for them there.
    /// `opensPaid`: a paid one opens its details, for those who may see the proof.
    func action(for share: JamiyaShare, by userId: String?, opensPaid: Bool = false) -> JamiyaShare.Action? {
        guard let userId else { return nil }
        func seesProof(_ payment: JamiyaPayment) -> Bool { [hostId, payment.payerId, payment.receiverId].contains(userId) }
        // Whoever covered it, once they were paid back: that payment, so they can report a mistake in it too.
        if opensPaid, share.cover != nil, let back = share.paidBy, back.receiverId == userId { return .payment(back) }
        // Covered: paid, for the round. The debt to whoever covered opens from CoverDebts and Money owed.
        // The host also gets to a refused repayment from there.
        if let cover = share.cover {
            return seesProof(cover) && (opensPaid || userId == hostId && refusedPayment(of: share, for: userId) != nil) ? .payment(cover) : nil
        }
        if let payment = share.waitingPayment, seesProof(payment) { return .payment(payment) }
        if share.isOpenDebt, share.memberId == userId || share.creditorId == userId { return .debt }
        if opensPaid, let payment = share.paidBy, seesProof(payment) { return .payment(payment) }
        // Nothing else to open: the payment that wasn't received.
        return refusedPayment(of: share, for: userId).map { .payment($0) }
    }

    /// The same on the Jam'iya's own page. A paid one opens for whoever got the money (31 Dec, Sarah):
    /// they may have marked it by mistake, and report it from there.
    func actionThisRound(for share: JamiyaShare, by userId: String?) -> JamiyaShare.Action? {
        let gotIt = [share.cover, share.paidBy].contains { $0 != nil && $0?.receiverId == userId }
        return action(for: share, by: userId, opensPaid: gotIt)
    }
    /// Marked as paid by an older version of the app, for whoever receives that round: no payment
    /// was saved, so there is nothing to open. A tap says how to report it.
    func isOldPaidMark(_ share: JamiyaShare, for userId: String?) -> Bool {
        share.state == .paid && share.paidBy == nil && share.cover == nil && userId != nil && share.receiverId == userId
    }

    /// No covering after the last round. While I still have to record my own payment for this round
    /// (`needsToPay`), Cover is shown but dimmed.
    func canCover(_ share: JamiyaShare, by userId: String?) -> Bool { status == .active && share.canBeCovered(by: userId) }

    /// Only whoever is owed can say they got it in cash, while nothing else was sent for it.
    func canReceiveCash(_ share: JamiyaShare, by userId: String?) -> Bool {
        status != .waiting && userId != nil && share.creditorId == userId && share.memberId != userId && share.needsPayment
    }

    /// What a report about a payment starts with:
    /// "Sarah's payment to Fatima, round 2, BHD 50.000: not received." ("not confirmed yet.",
    /// after 3 days "not answered for 5 days.", or "marked as paid.")
    func reportLine(for payment: JamiyaPayment, now: Date = .now, name: (String) -> String) -> String {
        let what = payment.kind == .repayment ? "repayment" : "payment"
        let forWhom = payment.kind == .cover ? " for \(name(payment.memberId))" : ""
        let status = switch payment.status {
        case .sent: isUnanswered(payment, now: now) ? "not answered for \(daysWaited(payment, now: now)) days" : "not confirmed yet"
        case .rejected: "not received"
        case .confirmed: "marked as paid"
        }
        return "\(name(payment.payerId))'s \(what) to \(name(payment.receiverId))\(forWhom), round \(payment.round), \(monthlyContribution.formatted()): \(status)."
    }

    /// The last payment of this share, when the receiver said it didn't arrive: for whoever sent it,
    /// the receiver and the host, to look at its proof and report a problem. Nil once a new one was sent, or it's settled.
    func refusedPayment(of share: JamiyaShare, for userId: String?) -> JamiyaPayment? {
        guard let userId, !share.isClosed, let payment = share.refused else { return nil }
        return [hostId, payment.payerId, payment.receiverId].contains(userId) ? payment : nil
    }

    // MARK: - After the last round

    enum FinishedState: Equatable, Sendable {
        /// Someone owes me, or I owe someone (a receiver, or whoever covered).
        case myMoneyOwed
        /// A receiver is still waiting for money.
        case owedBetweenOthers
        /// Nothing is owed, but a payment waits for its receiver's answer.
        case unanswered
        case everyonePaid
        /// Nothing is owed, but a debt was forgiven rather than paid.
        case allSettled
    }

    func finishedState(for userId: String, now: Date = .now) -> FinishedState {
        let ledger = ledger(now: now)
        if !ledger.debts(of: userId).isEmpty || !ledger.debts(owedTo: userId).isEmpty { return .myMoneyOwed }
        if !ledger.debtsToReceivers.isEmpty { return .owedBetweenOthers }
        if !ledger.unanswered.isEmpty { return .unanswered }
        return ledger.shares.contains { $0.state == .forgiven && $0.coveredBy == nil } ? .allSettled : .everyonePaid
    }

    /// Payments waiting for this person's answer.
    func paymentsToAnswer(by userId: String) -> [JamiyaPayment] {
        (payments ?? [:]).values.filter { canAnswer($0, by: userId) }.sorted { $0.sentAt < $1.sentAt }
    }

    /// Payments this person can answer that none of these rows already shows, nor CoverDebts.
    func paymentsToAnswer(by userId: String, notIn rows: [JamiyaShare], now: Date = .now) -> [JamiyaPayment] {
        let shown = Set((rows + coverDebts(for: userId, now: now).toCheck).compactMap { $0.waitingPayment?.id })
        return paymentsToAnswer(by: userId).filter { !shown.contains($0.id) }
    }

    /// Only whoever was paid. (Benah's team answers through a report, see AdminService.)
    func canAnswer(_ payment: JamiyaPayment, by userId: String) -> Bool {
        payment.status == .sent && payment.receiverId == userId
    }

    /// Sent more than 3 days ago, and still no answer.
    func isUnanswered(_ payment: JamiyaPayment, now: Date = .now) -> Bool {
        payment.status == .sent && now > payment.sentAt.addingTimeInterval(Double(Self.answerDays) * 24 * 3600)
    }

    /// Whole days since it was sent. At least 3: it's only shown once that long has passed.
    func daysWaited(_ payment: JamiyaPayment, now: Date = .now) -> Int {
        max(Int(now.timeIntervalSince(payment.sentAt) / (24 * 3600)), Self.answerDays)
    }

    /// This payment as it is now: a page that stays open keeps the copy it was opened with.
    /// Opened while Undo was still offered: the saved one, once it's there.
    func latest(_ payment: JamiyaPayment) -> JamiyaPayment {
        if let now = payments?[payment.id] { return now }
        guard payment.isOnlyOnThisPhone else { return payment }
        return (payments ?? [:]).values.first {
            $0.round == payment.round && $0.memberId == payment.memberId && $0.payerId == payment.payerId
                && $0.receiverId == payment.receiverId && $0.kind == payment.kind && $0.method == .cash
                && $0.status == .confirmed && $0.sentAt >= payment.sentAt.addingTimeInterval(-60)
        } ?? payment
    }

    /// "Report a problem" on a payment (31 Dec): one that wasn't received, mine as soon as it's sent,
    /// or one I confirmed by mistake.
    func canReport(_ payment: JamiyaPayment, by userId: String?) -> Bool {
        switch payment.status {
        case .sent: payment.payerId == userId
        case .rejected: true
        // Not while Undo is still offered: it isn't saved yet.
        case .confirmed: payment.receiverId == userId && !payment.isOnlyOnThisPhone && canChangeAnswer(of: payment)
        }
    }

    /// The receiver's answer (or the host's, in older ones) can be changed once, by an admin. Not after
    /// something newer was recorded for the same share: it would count twice, or leave a repayment
    /// to someone who isn't owed any more.
    func canChangeAnswer(of payment: JamiyaPayment) -> Bool {
        payment.kind != .forgiven && payment.status != .sent && !decidedByBenah(payment) && newerPayment(than: payment) == nil
    }
    func newerPayment(than payment: JamiyaPayment) -> JamiyaPayment? {
        (payments ?? [:]).values.first {
            $0.id != payment.id && $0.round == payment.round && $0.memberId == payment.memberId
                && $0.status != .rejected && $0.sentAt > payment.sentAt
        }
    }

    /// Answered by an admin, through a report. (Forgiving a debt isn't an answer.)
    func decidedByBenah(_ payment: JamiyaPayment) -> Bool {
        guard payment.kind != .forgiven, let who = payment.answeredBy else { return false }
        return who != payment.receiverId && who != hostId
    }

    /// An admin never decides in their own Jam'iya's payment: one they made, got, owe or host.
    func canDecide(_ payment: JamiyaPayment, admin: String) -> Bool {
        payment.status == .sent && ![hostId, payment.payerId, payment.receiverId, payment.memberId].contains(admin)
    }

    /// What the admin who took a report by `reporter` can still make of the payment: any answer while
    /// it has none, either one after the receiver said it didn't arrive ("not received" then stays, as
    /// Benah's decision), and "not received" after they confirmed it, only when the receiver reported it themselves.
    func canMark(_ payment: JamiyaPayment, received: Bool, admin: String, reporter: String?) -> Bool {
        guard ![hostId, payment.payerId, payment.receiverId, payment.memberId].contains(admin) else { return false }
        switch payment.status {
        case .sent: return true
        case .rejected: return canChangeAnswer(of: payment)
        case .confirmed: return !received && reporter == payment.receiverId && canChangeAnswer(of: payment)
        }
    }

    /// Reminders due now: payment id → which day's (1 to 3). Each day once; missed days aren't made up for.
    func answerRemindersDue(now: Date = .now) -> [String: Int] {
        (payments ?? [:]).values.filter { $0.status == .sent }.reduce(into: [:]) { due, payment in
            let day = min(Int(now.timeIntervalSince(payment.sentAt) / (24 * 3600)), Self.answerDays)
            if day > (answerReminders?[payment.id] ?? 0) { due[payment.id] = day }
        }
    }

    // MARK: - Moving on by date

    /// The round that should be running today (never earlier than the current one).
    func roundDue(now: Date = .now) -> Int {
        guard status == .active else { return currentRound }
        var round = currentRound
        while round < memberCount, date(ofRound: round + 1) <= now { round += 1 }
        return round
    }

    /// The last round is over: everything is settled, or its 3 extra days are. What's left is then
    /// a debt, or a payment still waiting for its answer (which can come after the end too).
    func isDueToFinish(now: Date = .now) -> Bool {
        guard status == .active, currentRound >= memberCount, now >= date(ofRound: currentRound) else { return false }
        return now > graceEnd(ofRound: currentRound)
            || ledger(now: now).shares(inRound: currentRound).allSatisfy(\.isSettledForReceiver)
    }

    /// The next round's date has come, or the last round is over (JamiyaService.moveOnIfDue).
    func isDueToMoveOn(now: Date = .now) -> Bool {
        status == .active && (roundDue(now: now) > currentRound || isDueToFinish(now: now))
    }

    /// With a debt nobody moves to an earlier turn.
    func hasDebt(_ userId: String, now: Date = .now) -> Bool { !ledger(now: now).debts(of: userId).isEmpty }
}

// MARK: - Repaying whoever covered

/// Debts to someone who covered a payment, from any round. The rounds themselves show them as
/// paid, so these have one row of their own in the Jam'iya.
struct CoverDebts: Sendable {
    /// Repayments waiting for my answer. Oldest first.
    var toCheck: [JamiyaShare] = []
    /// I still have to repay these.
    var iOwe: [JamiyaShare] = []
    /// I repaid, not confirmed yet.
    var sent: [JamiyaShare] = []

    enum Status: Equatable, Sendable { case toCheck(JamiyaPayment), iOwe([String]), sent }

    /// What the row is about: the first of these that applies.
    var status: Status? {
        if let payment = toCheck.first?.waitingPayment { return .toCheck(payment) }
        if !iOwe.isEmpty { return .iOwe(Set(iOwe.map(\.creditorId)).sorted()) }
        return sent.isEmpty ? nil : .sent
    }
    /// The one debt it opens. Nil when there are several: then it opens the list.
    var onlyDebt: JamiyaShare? {
        let mine = iOwe.isEmpty ? sent : iOwe
        return mine.count == 1 ? mine[0] : nil
    }
}

extension Jamiya {
    func coverDebts(for userId: String, now: Date = .now) -> CoverDebts {
        let debts = ledger(now: now).openDebts.filter { $0.coveredBy != nil }
        let mine = debts.filter { $0.memberId == userId }
        return CoverDebts(
            toCheck: debts.filter { share in share.waitingPayment.map { canAnswer($0, by: userId) } ?? false }
                .sorted { ($0.waitingPayment?.sentAt ?? .now, $0.id) < ($1.waitingPayment?.sentAt ?? .now, $1.id) },
            iOwe: mine.filter(\.needsPayment),
            sent: mine.filter { $0.waitingPayment != nil })
    }
}

// MARK: - Earlier rounds, for one member

/// What is still open from earlier rounds that I can do something about, or am waiting on.
/// What others owe me isn't here (it's in Money owed), unless their payment waits for my answer.
/// Nor is anything that was covered: that round is paid (see CoverDebts).
struct EarlierRounds: Sendable {
    enum Kind: Hashable, Sendable {
        /// A payment waiting for my answer.
        case toCheck(JamiyaPayment)
        case iOwe
        /// My debt, or one I'm covering: sent, not confirmed yet.
        case sent(JamiyaPayment)
        /// Between two others.
        case canCover
    }
    struct Item: Hashable, Sendable {
        let share: JamiyaShare
        let kind: Kind

        var round: Int { share.round }
        var opensPayment: Bool { if case .toCheck = kind { true } else { false } }
        var receiverId: String {
            switch kind {
            case .toCheck(let payment), .sent(let payment): payment.receiverId
            case .iOwe, .canCover: share.creditorId
            }
        }
    }
    /// The one line in the Jam'iya: the first of these that applies.
    enum Status: Equatable, Sendable {
        case toCheck(Int), iOwe([String]), sent, stillOwed(Int)
    }

    var items: [Item] = []

    /// Newest round first.
    var rounds: [Int] { Set(items.map(\.round)).sorted(by: >) }

    func status(ofRound round: Int) -> Status? { EarlierRounds(items: items.filter { $0.round == round }).status }

    var status: Status? {
        let checks = items.filter(\.opensPayment).count
        if checks > 0 { return .toCheck(checks) }
        let creditors = Set(items.filter { $0.kind == .iOwe }.map(\.receiverId))
        if !creditors.isEmpty { return .iOwe(creditors.sorted()) }
        if items.contains(where: { if case .sent = $0.kind { true } else { false } }) { return .sent }
        return items.isEmpty ? nil : .stillOwed(items.count)
    }
}

extension Jamiya {
    /// In a finished Jam'iya every round is an earlier one, but nothing can be covered any more.
    func earlierRounds(for userId: String, now: Date = .now) -> EarlierRounds {
        let ledger = ledger(now: now)
        let checks = paymentsToAnswer(by: userId).filter { isOver(round: $0.round) }
        let toCheck = checks.compactMap { payment in
            ledger.share(round: payment.round, member: payment.memberId)
                .flatMap { $0.coveredBy == nil ? EarlierRounds.Item(share: $0, kind: .toCheck(payment)) : nil }
        }
        let checked = Set(toCheck.map(\.share.id))
        let others: [EarlierRounds.Item] = (ledger.debtsToReceivers + ledger.unanswered).compactMap { share in
            guard isOver(round: share.round), !checked.contains(share.id) else { return nil }
            if let payment = share.waitingPayment {
                return share.memberId == userId || payment.payerId == userId ? EarlierRounds.Item(share: share, kind: .sent(payment)) : nil
            }
            if share.memberId == userId { return EarlierRounds.Item(share: share, kind: .iOwe) }
            return status == .active && share.canBeCovered(by: userId) ? EarlierRounds.Item(share: share, kind: .canCover) : nil
        }
        return EarlierRounds(items: toCheck + others)
    }
}

// MARK: - Money owed across all my Jam'iyas

/// One open debt, with the Jam'iya it belongs to.
struct JamiyaDebt: Identifiable, Hashable, Sendable {
    let jamiyaId: String
    let jamiyaName: String
    let amount: Money
    /// The day of the round it's from.
    let date: Date
    let share: JamiyaShare

    var id: String { "\(jamiyaId)-\(share.id)" }

    init(_ share: JamiyaShare, in jamiya: Jamiya) {
        jamiyaId = jamiya.id
        jamiyaName = jamiya.name
        amount = jamiya.monthlyContribution
        date = jamiya.date(ofRound: share.round)
        self.share = share
    }
}

/// Everything one person owes and is owed. Newest round first.
struct MoneyOwedSummary: Sendable {
    var owedToMe: [JamiyaDebt] = []
    var iOwe: [JamiyaDebt] = []

    var totalOwedToMe: Money { Self.total(owedToMe) }
    var totalIOwe: Money { Self.total(iOwe) }
    var isEmpty: Bool { owedToMe.isEmpty && iOwe.isEmpty }
    /// Under Money owed in Profile. Nil when nothing is owed.
    var text: String? {
        let parts = [owedToMe.isEmpty ? nil : "You're owed \(totalOwedToMe.formatted())",
                     iOwe.isEmpty ? nil : "You owe \(totalIOwe.formatted())"].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func total(_ debts: [JamiyaDebt]) -> Money { debts.reduce(.zero) { $0 + $1.amount } }
}

extension Array where Element == Jamiya {
    /// The open debts of `userId` in all these Jam'iyas, the finished ones included.
    func moneyOwed(for userId: String, now: Date = .now) -> MoneyOwedSummary {
        var summary = MoneyOwedSummary()
        for jamiya in self {
            let ledger = jamiya.ledger(now: now)
            summary.owedToMe += ledger.debts(owedTo: userId).map { JamiyaDebt($0, in: jamiya) }
            summary.iOwe += ledger.debts(of: userId).map { JamiyaDebt($0, in: jamiya) }
        }
        summary.owedToMe.sort { ($1.date, $0.id) < ($0.date, $1.id) }
        summary.iOwe.sort { ($1.date, $0.id) < ($0.date, $1.id) }
        return summary
    }
}
