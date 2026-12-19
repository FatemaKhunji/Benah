// CalendarEventDraft.swift
//
// Purpose: describes ONE event that "Add to Calendar" will save: its title, notes,
// the day, and when the reminder rings. It is plain data, so it can be tested
// without touching the phone's Calendar.
//
// 📘 Learning note: why a separate "draft"?
// The part that talks to the real Calendar (EventKit) needs permission and a real
// phone, so it can't be tested easily. By building the event's details here first,
// we can test the important decisions (title, day, reminder) with simple unit tests.
//
// The event is an ALL-DAY event on the given day, in Bahrain time. The reminder rings
// at 9:00 in the morning of the day before: an all-day event starts at 00:00, and
// 15 hours before midnight is 09:00 the day before.

import Foundation

struct CalendarEventDraft: Equatable {
    let title: String
    let notes: String
    /// 00:00 Bahrain on the day of the event.
    let day: Date
    /// Seconds from the start of that day to when the reminder rings (negative = before).
    let reminderOffset: TimeInterval

    static let defaultReminderOffset: TimeInterval = -15 * 3600

    /// A Jam'iya payment that is due on `dueDay`.
    static func jamiyaPayment(groupName: String, amount: Money, dueDay: Date) -> CalendarEventDraft {
        CalendarEventDraft(
            title: "Pay \(amount.formatted()) - \(groupName)",
            notes: "Jam'iya payment for \(groupName). Due by the end of the day. Added from Benah.",
            day: BenahTime.startOfDay(dueDay),
            reminderOffset: defaultReminderOffset)
    }

    /// A Lammah gathering on `day`.
    static func lammahGathering(title: String, day: Date) -> CalendarEventDraft {
        CalendarEventDraft(
            title: "Lammah: \(title)",
            notes: "Gathering planned in Benah.",
            day: BenahTime.startOfDay(day),
            reminderOffset: defaultReminderOffset)
    }
}
