// ThisWeekWidgetTests.swift
// What the app saves for the large "This week" widget.

import XCTest
@testable import Benah

final class ThisWeekWidgetTests: XCTestCase {
    private func bh(_ d: Int, _ h: Int = 0) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!
    }

    private func jamiya(_ id: String, day: Int) -> Jamiya {
        var j = Jamiya(id: id, name: id, hostId: "host", memberIds: ["host", "me"], memberCount: 2,
                       monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1", startDate: bh(day))
        j.status = .active
        j.currentRound = 1
        return j
    }

    func testEveryJamiyaByDateThenUndated_andNeverAnAmount() {
        var qattah = Qattah(id: "q", title: "Dinner", kind: .equal, hostId: "host", participantIds: ["host", "me"])
        qattah.shares = ["me": Money(dinars: 6)]
        let week = UpNextBuilder.week(jamiyas: [jamiya("later", day: 20), jamiya("today", day: 17), jamiya("far", day: 30),
                                                jamiya("late", day: 15)],
                                      lammahs: [], qattahs: [qattah], me: "me", now: bh(17, 9))
        XCTAssertEqual(week.map(\.title), ["late", "today", "later", "Dinner"])
        XCTAssertTrue(week.allSatisfy { $0.amountFils == nil })
    }

    func testOutingCarriesItsStartTime() {
        var lammah = Lammah(id: "l", title: "Pool Day", hostId: "me", participantIds: ["me"],
                            approach: .dateFirst, joinCode: "L-TEST1")
        lammah.stage = .confirmed
        lammah.confirmedDate = bh(17)
        XCTAssertEqual(UpNextBuilder.item(for: lammah, me: "me", now: bh(17, 9))?.date, bh(17))
        lammah.confirmedParts = [.isha]
        XCTAssertEqual(UpNextBuilder.item(for: lammah, me: "me", now: bh(17, 21))?.date, bh(17, 20))
    }

    func testOlderSavedSummaryStillLoads() throws {
        let old = #"{"items":[{"id":"a","module":"jamiya","step":"payJamiya","title":"A","detail":"b"}]}"#
        let snapshot = try JSONDecoder().decode(UpNextSnapshot.self, from: Data(old.utf8))
        XCTAssertEqual(snapshot.items.count, 1)
        XCTAssertNil(snapshot.week)
    }
}
