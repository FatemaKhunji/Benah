// CalendarEventDraft.swift
//
// Purpose: describes ONE event that "Add to Calendar" will save: its title, notes,
// when it starts and ends, and when the reminders ring. It is plain data, so it can
// be tested without touching the phone's Calendar.
//
// 📘 Learning note: why a separate "draft"?
// The part that talks to the real Calendar (EventKit) needs permission and a real
// phone, so it can't be tested easily. By building the event's details here first,
// we can test the important decisions (times, reminders) with simple unit tests.
//
// Two kinds of event:
// • ALL-DAY (a Jam'iya payment, or a gathering with no time picked): reminders at
//   9:00 the day before and 9:00 on the day, like Apple's own defaults. (An all-day
//   event starts at 00:00, so 15 hours before is 9:00 the day before, and 9 hours
//   after is 9:00 on the day.)
// • TIMED (a Lammah gathering with parts of the day, like Maghrib – Isha): it runs from
//   the start of the first part to the end of the last one, with reminders 1 day
//   before and 2 hours before it starts.

import Foundation

struct CalendarEventDraft: Equatable {
    let title: String
    let notes: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    /// Seconds from `start` to each reminder (negative = before).
    let reminderOffsets: [TimeInterval]
    /// Identifies this event for CalendarAddedLog.
    var key: String { "\(title)|\(Int(start.timeIntervalSince1970))" }

    static let allDayReminders: [TimeInterval] = [-15 * 3600, 9 * 3600]
    static let timedReminders: [TimeInterval] = [-24 * 3600, -2 * 3600]

    /// A Jam'iya payment that is due on `dueDay` (due by the end of that day).
    static func jamiyaPayment(groupName: String, amount: Money, dueDay: Date,
                              round: Int? = nil, of totalRounds: Int? = nil) -> CalendarEventDraft {
        let day = BenahTime.startOfDay(dueDay)
        var title = "Pay \(amount.formatted()) - \(groupName)"
        if let round, let totalRounds { title += " (round \(round) of \(totalRounds))" }
        return CalendarEventDraft(
            title: title,
            notes: "Jam'iya payment for \(groupName). Due by the end of the day. Added from Benah.",
            start: day, end: day, isAllDay: true,
            reminderOffsets: allDayReminders)
    }

    /// One event for each round from `first` to the last round, each on its own due day.
    static func jamiyaPayments(_ jamiya: Jamiya, fromRound first: Int) -> [CalendarEventDraft] {
        let start = max(first, 1)
        guard jamiya.memberCount >= start else { return [] }
        return (start...jamiya.memberCount).map { round in
            jamiyaPayment(groupName: jamiya.name, amount: jamiya.monthlyContribution,
                          dueDay: jamiya.dueDayStart(ofRound: round),
                          round: round, of: jamiya.memberCount)
        }
    }
    
    /// A Lammah gathering on `day`. With `parts` (Maghrib, Isha …) it is a timed event.
    static func lammahGathering(title: String, day: Date, parts: [DayPart]? = nil) -> CalendarEventDraft {
        let dayStart = BenahTime.startOfDay(day)
        let name = "Lammah: \(title)"
        let notes = "Gathering planned in Benah."

        guard let parts, !parts.isEmpty, Set(parts) != Set(DayPart.allCases),
              let first = parts.min(), let last = parts.max() else {
            return CalendarEventDraft(
                title: name, notes: notes, start: dayStart, end: dayStart, isAllDay: true,
                reminderOffsets: allDayReminders)
        }

        let start = BenahTime.calendar.date(byAdding: .hour, value: first.startHour, to: dayStart) ?? dayStart
        let end = BenahTime.calendar.date(byAdding: .hour, value: last.endHour, to: dayStart) ?? start
        return CalendarEventDraft(
            title: name, notes: notes, start: start, end: end, isAllDay: false,
            reminderOffsets: timedReminders)
    }
}
// MARK: - Choices for the Add to Calendar menu

/// One entry in the Add to Calendar menu: a label and the events it adds.
struct CalendarChoice: Identifiable, Equatable {
    let title: String
    let drafts: [CalendarEventDraft]
    var id: String { title }

    static func single(_ draft: CalendarEventDraft) -> CalendarChoice {
        CalendarChoice(title: "Add to Calendar", drafts: [draft])
    }

    /// What to offer on a Jam'iya screen in `round`, depending on whether I paid it.
    static func jamiya(_ jamiya: Jamiya, round: Int, iHavePaid: Bool) -> [CalendarChoice] {
        if iHavePaid {
            let next = CalendarEventDraft.jamiyaPayments(jamiya, fromRound: round + 1)
            guard !next.isEmpty else { return [] }
            return [CalendarChoice(title: next.count == 1 ? "Next payment" : "Next payments",
                                   drafts: next)]
        }
        let all = CalendarEventDraft.jamiyaPayments(jamiya, fromRound: round)
        guard let thisOne = all.first else { return [] }
        var choices = [CalendarChoice(title: "This payment", drafts: [thisOne])]
        if all.count > 1 {
            choices.append(CalendarChoice(title: "All remaining payments", drafts: all))
        }
        return choices
    }
}
