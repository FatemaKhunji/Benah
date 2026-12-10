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
        status == .waiting && everyoneJoined && (startDate.map { $0 <= now } ?? false)
    }

    /// Unpaid after this round's due date.
    func isLate(_ userId: String, now: Date = .now) -> Bool {
        status == .active && !hasPaid(userId) && now > dueDate(ofRound: currentRound)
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

    // Small helpers shared by the Jam'iya rules (pure data, no dates).
    var invited: [String] { invitedIds ?? [] }
    /// Every place is taken by someone who has joined (no pending invitations).
    var everyoneJoined: Bool { memberIds.count >= memberCount && invited.isEmpty }
    func hasPaid(_ userId: String) -> Bool { paidThisRound[userId] == true }
}

// MARK: - Start date default

extension Jamiya {
    /// The day the Create Jam'iya calendar opens on: today in Bahrain (00:00), never a month
    /// ahead. Today is allowed; earlier days are disabled.
    static func defaultStartDate(now: Date = .now) -> Date { BenahTime.startOfDay(now) }
}

// MARK: - Which list a Jam'iya belongs in

/// Where a Jam'iya appears for one person. Home and the Jam'iya tab both use this, so an
/// invitation that hasn't been accepted is never counted as "in progress".
enum JamiyaListGroup: Equatable, Sendable {
    case invitation, waiting, active, completed
}

extension Jamiya {
    func listGroup(for uid: String?) -> JamiyaListGroup {
        if let uid, invited.contains(uid) { return .invitation }
        switch status {
        case .waiting: return .waiting
        case .active: return .active
        case .completed: return .completed
        }
    }
}
