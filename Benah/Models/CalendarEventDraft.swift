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

    static let allDayReminders: [TimeInterval] = [-15 * 3600, 9 * 3600]
    static let timedReminders: [TimeInterval] = [-24 * 3600, -2 * 3600]

    /// A Jam'iya payment that is due on `dueDay` (due by the end of that day).
    static func jamiyaPayment(groupName: String, amount: Money, dueDay: Date) -> CalendarEventDraft {
        let day = BenahTime.startOfDay(dueDay)
        return CalendarEventDraft(
            title: "Pay \(amount.formatted()) - \(groupName)",
            notes: "Jam'iya payment for \(groupName). Due by the end of the day. Added from Benah.",
            start: day, end: day, isAllDay: true,
            reminderOffsets: allDayReminders)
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
