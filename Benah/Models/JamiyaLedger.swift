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
// • It counts as paid only once the receiver confirms it.
// • After the due day there are 3 more days. Then it's a debt to the receiver.
// • Anyone may cover a late payment: the late member then owes them instead.
// • Two opposite debts between the same two people cancel out.

import Foundation

/// One payment recorded in a Jam'iya. The money itself moves outside Benah.
/// The reference and screenshot are kept apart (JamiyaPaymentProof), because only the payer,
/// the receiver and the host may see them.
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
    var answeredBy: String? = nil
    /// A reference or screenshot was saved with it.
    var hasProof: Bool = false
}

/// jamiyas/{id}/paymentProofs/{paymentId}: readable only by the payer, the receiver and the host.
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
}

struct JamiyaLedger: Sendable {
    let shares: [JamiyaShare]

    func share(round: Int, member: String) -> JamiyaShare? {
        shares.first { $0.round == round && $0.memberId == member }
    }
    func shares(inRound round: Int) -> [JamiyaShare] { shares.filter { $0.round == round } }
    var openDebts: [JamiyaShare] { shares.filter(\.isOpenDebt) }
    func debts(of userId: String) -> [JamiyaShare] { openDebts.filter { $0.memberId == userId } }
    func debts(owedTo userId: String) -> [JamiyaShare] { openDebts.filter { $0.creditorId == userId } }
}

extension Jamiya {
    /// Days to pay after the due day, before it becomes a debt.
    static let graceDays = 3
    /// The host may answer for a receiver who hasn't after this long.
    static let hostAnswersAfter: TimeInterval = 3 * 24 * 3600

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
        var share = JamiyaShare(round: round, memberId: member, receiverId: receiver, creditorId: creditor,
                                coveredBy: cover?.payerId, isDebt: cover != nil || now > end, state: .unpaid)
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
        } else if let waiting = payments.last(where: { $0.status == .sent }) {
            share.state = .waiting(waiting)
        } else {
            if let last = payments.last, last.status == .rejected, last.payerId == member { share.rejected = last }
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

    /// I still have to pay this round (not while a payment is waiting for its answer).
    func needsToPay(_ userId: String, now: Date = .now) -> Bool {
        status == .active && currentShare(of: userId, now: now)?.needsPayment == true
    }

    /// How many payments this round needs, and how many are settled.
    var roundProgress: (done: Int, total: Int) {
        let shares = ledger().shares(inRound: currentRound)
        return (shares.filter(\.isSettledForReceiver).count, shares.count)
    }

    /// Payments waiting for this person's answer: sent to them, or (host) left unanswered for 3 days.
    func paymentsToAnswer(by userId: String, now: Date = .now) -> [JamiyaPayment] {
        (payments ?? [:]).values.filter { canAnswer($0, by: userId, now: now) }.sorted { $0.sentAt < $1.sentAt }
    }

    /// The host never answers for a payment they made, or one made for them.
    func canAnswer(_ payment: JamiyaPayment, by userId: String, now: Date = .now) -> Bool {
        guard payment.status == .sent else { return false }
        if payment.receiverId == userId { return true }
        return userId == hostId && payment.payerId != userId && payment.memberId != userId
            && now > payment.sentAt.addingTimeInterval(Self.hostAnswersAfter)
    }

    // MARK: - Moving on by date

    /// The round that should be running today (never earlier than the current one).
    func roundDue(now: Date = .now) -> Int {
        guard status == .active else { return currentRound }
        var round = currentRound
        while round < memberCount, date(ofRound: round + 1) <= now { round += 1 }
        return round
    }

    /// The last round is over: everything is settled, or what's left has become a debt.
    func isDueToFinish(now: Date = .now) -> Bool {
        guard status == .active, currentRound >= memberCount, now >= date(ofRound: currentRound) else { return false }
        return ledger(now: now).shares(inRound: currentRound).allSatisfy { $0.isSettledForReceiver || $0.isDebt && $0.waitingPayment == nil }
    }

    /// With a debt nobody moves to an earlier turn.
    func hasDebt(_ userId: String, now: Date = .now) -> Bool { !ledger(now: now).debts(of: userId).isEmpty }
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
