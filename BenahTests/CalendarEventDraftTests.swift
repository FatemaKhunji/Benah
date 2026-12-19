// CalendarEventDraftTests.swift
//
// Purpose: tests for the little "event description" that the Add to Calendar button
// saves into the phone's Calendar: its title, notes, day and reminder.

import XCTest
@testable import Benah

final class CalendarEventDraftTests: XCTestCase {
    /// A moment given in Bahrain wall-clock time.
    private func bh(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testJamiyaPaymentTitleAndNotes() {
        let draft = CalendarEventDraft.jamiyaPayment(
            groupName: "Family circle", amount: Money(dinars: 50), dueDay: bh(2027, 1, 5))
        XCTAssertEqual(draft.title, "Pay BHD 50.000 - Family circle")
        XCTAssertTrue(draft.notes.contains("Family circle"))
    }

    func testLammahGatheringTitle() {
        let draft = CalendarEventDraft.lammahGathering(title: "Eid dinner", day: bh(2027, 3, 20))
        XCTAssertEqual(draft.title, "Lammah: Eid dinner")
    }

    func testDayIsMidnightInBahrainEvenIfGivenATime() {
        let draft = CalendarEventDraft.lammahGathering(title: "Dinner", day: bh(2027, 3, 20, 19, 30))
        XCTAssertEqual(draft.day, bh(2027, 3, 20))
    }

    func testReminderRingsAtNineInTheMorningTheDayBefore() {
        let draft = CalendarEventDraft.lammahGathering(title: "Dinner", day: bh(2027, 3, 20))
        let rings = draft.day.addingTimeInterval(draft.reminderOffset)
        XCTAssertEqual(rings, bh(2027, 3, 19, 9, 0))
    }
}
