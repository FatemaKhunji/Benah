// JamiyaSchedule.swift
// When each Jam'iya round happens and when its payment is due, in Bahrain time.
//
// 📘 Learning note: the rules
// • Round 1 is on the start date (00:00 Bahrain). Round n is n−1 months later,
//   counted from the START date every time, never from the previous round. So a
//   Jam'iya that starts on 31 January pays on 28/29 February, then 31 March again
//   (counting month by month from the previous round would get stuck on the 28th).
// • A round's contribution is due by the END of its day: 23:59:59 Bahrain. Nobody is
//   late while that day is still running.
// • All maths uses BenahTime.calendar, so a phone in another time zone gets the same
//   dates and deadlines.

import Foundation

extension Jamiya {
    /// Date of the first payout: the start date once set, otherwise an estimate (a month from today).
    var firstPayoutDate: Date {
        if let startDate { return startDate }
        return BenahTime.calendar.date(byAdding: .month, value: 1, to: BenahTime.today) ?? BenahTime.today
    }

    /// 00:00 Bahrain on the day of the given round (its payout and payment day).
    func date(ofRound round: Int) -> Date {
        let first = BenahTime.startOfDay(firstPayoutDate)
        return BenahTime.calendar.date(byAdding: .month, value: max(round, 1) - 1, to: first) ?? first
    }

    /// The day a round's contribution is due starts here (the same day as its payout).
    func dueDayStart(ofRound round: Int) -> Date { date(ofRound: round) }

    /// Contributions are due by the END of the round's day (23:59:59 Bahrain).
    func dueDate(ofRound round: Int) -> Date {
        let start = dueDayStart(ofRound: round)
        let nextDay = BenahTime.calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return nextDay.addingTimeInterval(-1)
    }

    /// 00:00 Bahrain on the day before the round's due day: "due tomorrow" notices start here.
    func reminderStart(ofRound round: Int) -> Date {
        BenahTime.calendar.date(byAdding: .day, value: -1, to: dueDayStart(ofRound: round))
            ?? dueDayStart(ofRound: round).addingTimeInterval(-86_400)
    }

    /// Payout date of the last round.
    var lastPayoutDate: Date { date(ofRound: memberCount) }

    /// Day of the month payments fall on (from the start date), e.g. 31.
    var paymentDayOfMonth: Int { BenahTime.calendar.component(.day, from: firstPayoutDate) }

    /// True before the scheduled start date.
    func hasNotStartedYet(now: Date = .now) -> Bool { status == .active && firstPayoutDate > now }

    /// Waiting, everyone's in, and the start date has come: time to start automatically.
    func isDueToStart(now: Date = .now) -> Bool {
        status == .waiting && everyoneJoined && (startDate.map { $0 <= now } ?? false) && !needsNewStartDate(now: now)
    }

    /// Everyone's in, but the last person joined after the start day: it waits for the host to
    /// pick a new date, so nobody starts late or in debt. If it was full in time, it still starts
    /// by itself, even when nobody opens the app until later.
    func needsNewStartDate(now: Date = .now) -> Bool {
        guard status == .waiting, everyoneJoined, let startDate else { return false }
        let startDay = BenahTime.startOfDay(startDate)
        guard startDay < BenahTime.startOfDay(now) else { return false }
        // Not known for everyone (joined with an older version): ask for a new date, to be safe.
        guard let fullSince else { return true }
        return BenahTime.startOfDay(fullSince) > startDay
    }

    /// When the last member joined: each one accepts the rules as they join.
    /// Nil if that wasn't saved for someone. (The host is in from the start.)
    private var fullSince: Date? {
        let joined = memberIds.filter { $0 != hostId }.map { rulesAccepted?[$0] }
        return joined.contains(nil) ? nil : joined.compactMap(\.self).max()
    }

    /// Unpaid after this round's due date (not while a payment is waiting for its answer).
    func isLate(_ userId: String, now: Date = .now) -> Bool {
        needsToPay(userId, now: now) && now > dueDate(ofRound: currentRound)
    }

    /// Whole Bahrain days until the first payout (0 or less = today or past).
    func daysUntilStart(now: Date = .now) -> Int { BenahTime.days(from: now, to: firstPayoutDate) }

    /// "Starts today" / "Starts tomorrow" / "Starts in 10 days"
    func startsInText(now: Date = .now) -> String {
        let days = daysUntilStart(now: now)
        switch days {
        case ...0: return "Starts today"
        case 1: return "Starts tomorrow"
        default: return "Starts in \(days) days"
        }
    }

    /// Which automatic notice is due now for the current round, if any.
    enum NoticeDue: Equatable { case none, dueTomorrow, dueToday, missed }

    func noticeDue(now: Date = .now) -> NoticeDue {
        guard status == .active else { return .none }
        let round = currentRound
        if now > dueDate(ofRound: round) { return .missed }
        if now >= dueDayStart(ofRound: round) { return .dueToday }
        if now >= reminderStart(ofRound: round) { return .dueTomorrow }
        return .none
    }

    // The same, at the current moment (what the screens use).
    var hasNotStartedYet: Bool { hasNotStartedYet(now: .now) }
    var isDueToStart: Bool { isDueToStart(now: .now) }
    var startsInText: String { startsInText(now: .now) }
    var needsNewStartDate: Bool { needsNewStartDate(now: .now) }

    /// Remembers that this member accepted this Jam'iya's rules (before joining).
    mutating func acceptRules(as userId: String) {
        var accepted = rulesAccepted ?? [:]
        accepted[userId] = .now
        rulesAccepted = accepted
    }

    // Small helpers shared by the Jam'iya rules (pure data, no dates).
    var invited: [String] { invitedIds ?? [] }
    /// Every place is taken by someone who has joined (no pending invitations).
    /// The host can change the details only while nobody else is in it or invited: the others agreed to
    /// what they saw.
    var canEditDetails: Bool { status == .waiting && memberIds.allSatisfy { $0 == hostId } }
    /// Only the start date, once that day is over and it didn't start: otherwise it would be stuck.
    func canMoveStartDate(now: Date = .now) -> Bool {
        guard status == .waiting else { return false }
        guard let startDate else { return true }
        return BenahTime.startOfDay(startDate) < BenahTime.startOfDay(now)
    }
    var everyoneJoined: Bool { memberIds.count >= memberCount && invited.isEmpty }
}

// MARK: - Start date default

extension Jamiya {
    /// The day the Create Jam'iya calendar opens on: today in Bahrain (00:00), never a month
    /// ahead. Today is allowed; earlier days are disabled.
    /// Tomorrow (Bahrain): a new Jam'iya can't start on the day it's created, so
    /// members have time to join and pick their turns.
    static func defaultStartDate(now: Date = .now) -> Date {
        BenahTime.calendar.date(byAdding: .day, value: 1, to: BenahTime.startOfDay(now)) ?? BenahTime.startOfDay(now)
    }
}

// MARK: - Which list a Jam'iya belongs in

/// Where a Jam'iya appears for one person. Home and the Jam'iya tab both use this, so an
/// invitation that hasn't been accepted is never counted as "in progress".
enum JamiyaListGroup: Equatable, Sendable {
    case invitation, waiting, active, completed
}

/// The filter button on the Jam'iya tab, with the same names as its sections.
enum JamiyaFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All", needsAction = "Needs action", inProgress = "In progress", waiting = "Waiting to start"
    var id: Self { self }

    /// Shown when nothing matches.
    var emptyText: String {
        switch self {
        case .all: "No Jam'iyas yet"
        case .needsAction: "Nothing for you to do"
        case .inProgress: "Nothing in progress"
        case .waiting: "Nothing waiting to start"
        }
    }

    /// `swaps`: the Jam'iya's swap requests, once they're loaded.
    func keeps(_ jamiya: Jamiya, for uid: String, swaps: [SwapRequest] = [], now: Date = .now) -> Bool {
        switch self {
        case .all: true
        // Also when someone still owes me: I may have to remind them.
        case .needsAction: jamiya.needsAction(from: uid, swaps: swaps, now: now) || jamiya.hasMoneyOwed(for: uid, now: now)
        // Only while its rounds are running. Finished with money still owed is under All and Needs action.
        case .inProgress: jamiya.status == .active && !jamiya.hasNotStartedYet(now: now)
        case .waiting: jamiya.status == .waiting || jamiya.hasNotStartedYet(now: now)
        }
    }
}

extension Jamiya {
    /// Something only I can do. The most important one gives the card its place, its tag and its line,
    /// and puts it in the Needs action filter.
    enum MyAction: Equatable, Sendable {
        case owe(Money), late, pay(Money), check(Int), chooseTurn, swap

        /// The place among the cards: 1 is in front.
        var rank: Int {
            switch self {
            case .owe, .late: 1
            case .pay: 2
            case .check: 3
            case .chooseTurn: 4
            case .swap: 5
            }
        }
    }

    /// The most important thing I have to do here, or nil.
    func myAction(_ uid: String, swaps: [SwapRequest] = [], now: Date = .now) -> MyAction? {
        if status != .waiting {
            let iOwe = ledger(now: now).debts(of: uid).filter(\.needsPayment).count
            if iOwe > 0 { return .owe(monthlyContribution * iOwe) }
            if isLate(uid, now: now) { return .late }
            if needsToPay(uid, now: now) && !hasNotStartedYet(now: now) { return .pay(monthlyContribution) }
            let toCheck = paymentsToAnswer(by: uid).count
            if toCheck > 0 { return .check(toCheck) }
        } else if mustChooseTurn(uid) {
            return .chooseTurn
        }
        return swaps.needsMe(uid, in: self) ? .swap : nil
    }

    /// What needs me first, then running, waiting to start, and finished but not settled.
    func cardRank(for uid: String, swaps: [SwapRequest] = [], now: Date = .now) -> Int {
        if let action = myAction(uid, swaps: swaps, now: now) { return action.rank }
        switch status {
        case .active: return hasNotStartedYet(now: now) ? 7 : 6
        case .waiting: return 7
        case .completed: return 8
        }
    }

    func needsAction(from uid: String, swaps: [SwapRequest] = [], now: Date = .now) -> Bool {
        myAction(uid, swaps: swaps, now: now) != nil
    }

    /// I've joined, and it hasn't started: any free turn can be mine.
    func mustChooseTurn(_ uid: String) -> Bool {
        status == .waiting && joinedIds.contains(uid) && turns[uid] == nil && !freeTurns.isEmpty
    }

    /// My turn can still be swapped with someone's, so there can be swap requests.
    func canHaveSwaps(_ uid: String) -> Bool {
        guard let mine = turns[uid], canSwap(round: mine) else { return false }
        return turns.contains { $0.key != uid && canSwap(round: $0.value) }
            // Someone without a turn can ask for mine.
            || status == .waiting && joinedIds.contains { $0 != uid && turns[$0] == nil }
    }

    /// An open debt, whether I owe it or am owed it. Finished Jam'iyas count too.
    func hasMoneyOwed(for uid: String, now: Date = .now) -> Bool {
        let ledger = ledger(now: now)
        return !ledger.debts(of: uid).isEmpty || !ledger.debts(owedTo: uid).isEmpty
    }

    /// Finished, and nothing is left for me: it moves from the cards to the "Completed" row.
    func isPutAway(for uid: String, now: Date = .now) -> Bool {
        guard status == .completed, !hasMoneyOwed(for: uid, now: now) else { return false }
        return !(payments ?? [:]).values.contains {
            $0.status == .sent && [$0.memberId, $0.payerId, $0.receiverId].contains(uid)
        }
    }
}

extension [Jamiya] {
    /// The cards, front one first. The same rank keeps the order it came in.
    func inCardOrder(for uid: String, swaps: [String: [SwapRequest]] = [:], now: Date = .now) -> [Jamiya] {
        enumerated()
            .map { (rank: $0.element.cardRank(for: uid, swaps: swaps[$0.element.id] ?? [], now: now), place: $0.offset, jamiya: $0.element) }
            .sorted { ($0.rank, $0.place) < ($1.rank, $1.place) }
            .map(\.jamiya)
    }
}

extension Jamiya {
    /// An admin closed it while it was waiting to start: no round, so nobody ever paid.
    var closedBeforeStarting: Bool {
        status == .completed && currentRound == 0 && ledgerStart == nil && paidThisRound.isEmpty && (payments ?? [:]).isEmpty
    }

    func listGroup(for uid: String?) -> JamiyaListGroup {
        if let uid, invited.contains(uid) { return .invitation }
        switch status {
        case .waiting: return .waiting
        case .active: return .active
        case .completed: return .completed
        }
    }
}

// MARK: - Changing turns and swap requests

extension Jamiya {
    /// A member who already has a turn can move to a free one only while the Jam'iya is
    /// waiting and its start day (Bahrain calendar) hasn't come yet. From the start day on,
    /// even if it's still waiting for people, turns change only by swapping.
    func allowsDirectTurnChange(now: Date = .now) -> Bool {
        guard status == .waiting else { return false }
        // Not everyone has joined yet: it can't start, so turns stay open even on the start day.
        guard joinedIds.count >= memberCount, let startDate else { return true }
        return BenahTime.startOfDay(now) < BenahTime.startOfDay(startDate)
    }
}

extension SwapRequest {
    /// Still pending and both members still hold the turns it was made for, and those
    /// turns can still be swapped (not paid out, not completed).
    func isStillValid(in jamiya: Jamiya) -> Bool {
        guard status == .pending else { return false }
        if asksForTurn {
            // Only until it starts, while the asker still has none and the month is still theirs.
            guard let to = toUserIds.first else { return false }
            return jamiya.status == .waiting && jamiya.joinedIds.contains(fromUserId)
                && jamiya.turns[fromUserId] == nil && jamiya.turns[to] == toRound
        }
        guard let fromRound, jamiya.turns[fromUserId] == fromRound else { return false }
        guard jamiya.status != .completed, jamiya.status == .waiting || fromRound > jamiya.currentRound else { return false }
        if kind == .direct {
            guard let to = toUserIds.first, let toRound, jamiya.turns[to] == toRound else { return false }
            return jamiya.status == .waiting || toRound > jamiya.currentRound
        }
        return true
    }
}

/// Invitation reminders: one per member per Jam'iya every 30 minutes (the rules enforce it
/// with the server's clock; this only shows the right message first).
enum ReminderCooldown {
    static let interval: TimeInterval = 30 * 60

    /// Seconds left before another reminder is allowed, or nil if it can be sent now.
    static func remaining(lastSentAt: Date?, now: Date = .now) -> TimeInterval? {
        guard let lastSentAt else { return nil }
        let left = lastSentAt.addingTimeInterval(interval).timeIntervalSince(now)
        return left > 0 ? left : nil
    }

    /// "You reminded Ahmed 12 minutes ago. You can remind again in 18 minutes."
    static func message(name: String, lastSentAt: Date, now: Date = .now) -> String {
        let ago = max(0, Int(now.timeIntervalSince(lastSentAt) / 60))
        let left = max(1, Int(ceil((remaining(lastSentAt: lastSentAt, now: now) ?? 0) / 60)))
        let agoText = ago < 1 ? "just now" : "\(ago) minute\(ago == 1 ? "" : "s") ago"
        return "You reminded \(name) \(agoText). You can remind again in \(left) minute\(left == 1 ? "" : "s")."
    }
}
