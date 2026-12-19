// CalendarEventDraftTests.swift
//
// Purpose: tests for the little "event description" that the Add to Calendar button
// saves into the phone's Calendar: its title, times and reminders.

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

    func testWithoutTimesItIsAnAllDayEventAtMidnightInBahrain() {
        let draft = CalendarEventDraft.lammahGathering(title: "Dinner", day: bh(2027, 3, 20, 19, 30))
        XCTAssertTrue(draft.isAllDay)
        XCTAssertEqual(draft.start, bh(2027, 3, 20))
    }

    func testAllDayRemindersRingAtNineTheDayBeforeAndNineOnTheDay() {
        let draft = CalendarEventDraft.lammahGathering(title: "Dinner", day: bh(2027, 3, 20))
        let rings = draft.reminderOffsets.map { draft.start.addingTimeInterval($0) }
        XCTAssertEqual(rings, [bh(2027, 3, 19, 9, 0), bh(2027, 3, 20, 9, 0)])
    }

    func testGatheringWithTimesIsATimedEvent() {
        let draft = CalendarEventDraft.lammahGathering(
            title: "Dinner", day: bh(2027, 3, 20), parts: [.maghrib, .isha])
        XCTAssertFalse(draft.isAllDay)
        XCTAssertEqual(draft.start, bh(2027, 3, 20, 18, 0))
        XCTAssertEqual(draft.end, bh(2027, 3, 20, 23, 0))
    }

    func testTimedRemindersRingADayBeforeAndTwoHoursBefore() {
        let draft = CalendarEventDraft.lammahGathering(
            title: "Dinner", day: bh(2027, 3, 20), parts: [.maghrib, .isha])
        let rings = draft.reminderOffsets.map { draft.start.addingTimeInterval($0) }
        XCTAssertEqual(rings, [bh(2027, 3, 19, 18, 0), bh(2027, 3, 20, 16, 0)])
    }

    func testAllPartsOfTheDayStaysAnAllDayEvent() {
        let draft = CalendarEventDraft.lammahGathering(
            title: "Dinner", day: bh(2027, 3, 20), parts: DayPart.allCases)
        XCTAssertTrue(draft.isAllDay)
    }
    
    private func jamiya(rounds: Int = 3) -> Jamiya {
        Jamiya(id: "j", name: "Family", hostId: "a",
               memberIds: (0..<rounds).map { "u\($0)" }, memberCount: rounds,
               monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1", startDate: bh(2027, 1, 5))
    }

    func testJamiyaPaymentTitleShowsTheRound() {
        let draft = CalendarEventDraft.jamiyaPayment(
            groupName: "Family", amount: Money(dinars: 50), dueDay: bh(2027, 1, 5), round: 2, of: 5)
        XCTAssertEqual(draft.title, "Pay BHD 50.000 - Family (round 2 of 5)")
    }

    func testRemainingPaymentsHaveOneEventPerRoundOnItsDueDay() {
        let drafts = CalendarEventDraft.jamiyaPayments(jamiya(), fromRound: 2)
        XCTAssertEqual(drafts.map(\.start), [bh(2027, 2, 5), bh(2027, 3, 5)])
        XCTAssertEqual(drafts.first?.title, "Pay BHD 50.000 - Family (round 2 of 3)")
    }

    func testUnpaidRoundOffersThisPaymentAndAllRemaining() {
        let choices = CalendarChoice.jamiya(jamiya(), round: 1, iHavePaid: false)
        XCTAssertEqual(choices.map(\.title), ["This payment", "All remaining payments"])
        XCTAssertEqual(choices.map { $0.drafts.count }, [1, 3])
    }

    func testPaidRoundOffersOnlyTheNextPayments() {
        let choices = CalendarChoice.jamiya(jamiya(), round: 1, iHavePaid: true)
        XCTAssertEqual(choices.map(\.title), ["Next payments"])
    }

    func testLastRoundOffersOnlyThisPaymentUntilPaidThenNothing() {
        XCTAssertEqual(CalendarChoice.jamiya(jamiya(), round: 3, iHavePaid: false).map(\.title), ["This payment"])
        XCTAssertTrue(CalendarChoice.jamiya(jamiya(), round: 3, iHavePaid: true).isEmpty)
    }
    
    func testAddedLogRemembersEventsAndSkipsThemNextTime() {
        let defaults = UserDefaults(suiteName: "CalendarAddedLogTests-\(UUID().uuidString)")!
        let log = CalendarAddedLog(defaults: defaults)
        let drafts = CalendarEventDraft.jamiyaPayments(jamiya(), fromRound: 1)

        XCTAssertEqual(log.notYetAdded(drafts).count, 3)
        log.remember([drafts[0]])
        XCTAssertEqual(log.notYetAdded(drafts).count, 2)
        XCTAssertEqual(log.notYetAdded(drafts).first?.start, drafts[1].start)
    }
}
