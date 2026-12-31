// BenahTime.swift
// Benah's one clock: every Jam'iya date, deadline and "today" is worked out in
// Bahrain time (Asia/Bahrain, UTC+3, no daylight saving).
//
// 📘 Learning note: why not `Calendar.current`?
// `Calendar.current` uses the phone's own time zone. If a member travels to London
// (UTC+0) and their phone switches zone, "the start of 5 March" moves 3 hours, so a
// deadline could pass early or late, and two members could see different due days.
// Firestore stores absolute moments (Timestamps), so the moment itself is the same for
// everyone. Only turning it into a *day* depends on a time zone, and Benah always uses
// Bahrain's.

import Foundation

enum BenahTime {
    /// Bahrain's official time zone (UTC+3 all year).
    static let timeZone: TimeZone = TimeZone(identifier: "Asia/Bahrain") ?? TimeZone(secondsFromGMT: 3 * 3600)!

    /// Gregorian calendar in Bahrain time. Use this for every date calculation.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }()

    /// Midnight (00:00 Bahrain) at the start of the Bahrain day that contains `date`.
    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    /// Today's date at 00:00 Bahrain.
    static var today: Date { startOfDay(.now) }

    /// The day after `date`. Calendars where today can't be picked open on tomorrow's month, so
    /// on the last day of a month they show the next one.
    static func dayAfter(_ date: Date) -> Date {
        calendar.date(byAdding: .day, value: 1, to: startOfDay(date)) ?? startOfDay(date)
    }
    static var tomorrow: Date { dayAfter(.now) }

    /// Whole Bahrain days from `from`'s day to `to`'s day (0 = same day).
    static func days(from: Date, to: Date) -> Int {
        calendar.dateComponents([.day], from: startOfDay(from), to: startOfDay(to)).day ?? 0
    }

    /// The seven days, Sunday first, of the week that contains `date`.
    static func week(containing date: Date) -> [Date] {
        let day = startOfDay(date)
        let sinceSunday = calendar.component(.weekday, from: day) - 1 // Sunday = 1
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - sinceSunday, to: day) }
    }

    /// Moves a picked date (shown in any zone) to 00:00 Bahrain on the same calendar day
    /// the person saw. Used for the date picker, which shows days in Bahrain time.
    static func sameDayInBahrain(_ date: Date) -> Date { startOfDay(date) }
}

extension Date.FormatStyle {
    /// The same format, shown in Bahrain time (so a day never shifts on a phone abroad).
    var inBahrain: Date.FormatStyle {
        var style = self
        style.timeZone = BenahTime.timeZone
        style.calendar = BenahTime.calendar
        return style
    }
}
