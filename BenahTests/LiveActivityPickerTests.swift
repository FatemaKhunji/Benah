// LiveActivityPickerTests.swift
// What today's Live Activity shows, and when there shouldn't be one.

import XCTest
@testable import Benah

final class LiveActivityPickerTests: XCTestCase {
    private func bh(_ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: min))!
    }

    private func jamiya(paid: [String: Bool] = [:]) -> Jamiya {
        var j = Jamiya(id: "j", name: "Office", hostId: "host", memberIds: ["host", "me", "c"], memberCount: 3,
                       monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1", startDate: bh(17))
        j.status = .active
        j.currentRound = 1
        j.paidThisRound = paid
        return j
    }

    private func lammah(parts: [DayPart]?) -> Lammah {
        var l = Lammah(id: "l", title: "Pool Day", hostId: "host", participantIds: ["host", "me"],
                       approach: .dateFirst, joinCode: "L-TEST1")
        l.stage = .confirmed
        l.confirmedDate = bh(17)
        l.confirmedParts = parts
        l.attendance = ["host": true, "me": true]
        return l
    }

    private func pick(_ j: [Jamiya], _ l: [Lammah] = [], at now: Date) -> LiveActivityPicker.Pick? {
        LiveActivityPicker.pick(jamiyas: j, lammahs: l, me: "me", now: now)
    }

    func testUnpaidPaymentOnlyOnItsBahrainDay() {
        let j = jamiya(paid: ["host": true])
        XCTAssertNil(pick([j], at: bh(16, 23, 59)))
        let today = pick([j], at: bh(17, 0, 1))
        XCTAssertEqual(today?.attributes.kind, .payment)
        XCTAssertEqual(today?.attributes.deadline, bh(18).addingTimeInterval(-1))
        XCTAssertEqual(today?.state.countLabel, "1 of 3 paid")
        XCTAssertNil(pick([j], at: bh(18, 0, 1)), "late: no countdown")
    }

    func testNothingOncePaid() {
        XCTAssertNil(pick([jamiya(paid: ["me": true])], at: bh(17, 9)))
    }

    func testSoonestDeadlineWins() {
        let both = pick([jamiya()], [lammah(parts: [.isha, .maghrib])], at: bh(17, 9))
        XCTAssertEqual(both?.attributes.kind, .outing)
        XCTAssertEqual(both?.attributes.deadline, bh(17, 18))
        XCTAssertEqual(both?.state.countLabel, "2 going")
        // Once the outing has started, the payment is next.
        XCTAssertEqual(pick([jamiya()], [lammah(parts: [.maghrib])], at: bh(17, 19))?.attributes.kind, .payment)
    }

    func testOutingUnderWayCountsDownToItsEnd() {
        let long = lammah(parts: [.morning, .dhuhr, .asr, .maghrib]) // 8 am – 8 pm
        let now = bh(17, 15, 11)
        let outing = pick([], [long], at: now)
        XCTAssertEqual(outing?.attributes.kind, .outing)
        XCTAssertEqual(outing?.attributes.target(at: now), bh(17, 20))
        XCTAssertEqual(pick([], [long], at: bh(17, 7))?.attributes.target(at: bh(17, 7)), bh(17, 8))
        XCTAssertNil(pick([], [long], at: bh(17, 20)), "over")
        // A payment still to make matters more than an outing already going on.
        XCTAssertEqual(pick([jamiya()], [long], at: now)?.attributes.kind, .payment)
    }

    func testOutingWithNoTimeSaysToday() {
        let outing = pick([], [lammah(parts: nil)], at: bh(17, 9))
        XCTAssertEqual(outing?.attributes.hasTime, false)
        XCTAssertNil(pick([], [lammah(parts: nil)], at: bh(16, 9)))
    }

    func testNotGoingShowsNothing() {
        var l = lammah(parts: [.isha])
        l.attendance = ["me": false]
        XCTAssertNil(pick([], [l], at: bh(17, 9)))
    }
}
