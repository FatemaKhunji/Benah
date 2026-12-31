// HomeComingUpTests.swift
// The "Coming up" list on Home.

import XCTest
@testable import Benah

final class HomeComingUpTests: XCTestCase {
    private func bh(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// Round 1 is Ali's on 1 January, round 2 Sara's, round 3 Huda's.
    private func jamiya(_ status: Jamiya.Status = .active) -> Jamiya {
        Jamiya(id: "j", name: "Office", hostId: "ali", memberIds: ["ali", "sara", "huda"], memberCount: 3,
               monthlyContribution: Money(dinars: 50), status: status, joinCode: "ABC123",
               startDate: bh(2027, 1, 1), turns: ["ali": 1, "sara": 2, "huda": 3],
               currentRound: status == .active ? 1 : 0, ledgerStart: 1)
    }

    private func outing(on date: Date) -> Lammah {
        var lammah = Lammah(id: "l", title: "Beach day", hostId: "sara", participantIds: ["sara", "ali"],
                            approach: .dateFirst, joinCode: "L-TEST1")
        lammah.stage = .confirmed
        lammah.confirmedDate = date
        return lammah
    }

    func testMyOwnRoundIsNotAPayment() {
        let items = HomeComingUp.all(jamiyas: [jamiya()], lammahs: [], me: "ali", now: bh(2026, 12, 31))
        XCTAssertEqual(items.map(\.title), ["Your turn, BHD 150", "Pay BHD 50", "Pay BHD 50"])
        XCTAssertEqual(items[1].date, bh(2027, 2, 1), "the first payment is in Sara's round")
    }

    func testAPaymentAlreadySentMovesToTheNextRound() {
        var paid = jamiya()
        paid.payments = ["p": JamiyaPayment(id: "p", kind: .share, round: 1, memberId: "huda", payerId: "huda", receiverId: "ali",
                                            method: .cash, status: .sent, sentAt: bh(2027, 1, 1, 9))]
        let items = HomeComingUp.all(jamiyas: [paid], lammahs: [], me: "huda", now: bh(2027, 1, 1, 10))
        XCTAssertEqual(items.first?.title, "Pay BHD 50")
        XCTAssertEqual(items.first?.date, bh(2027, 2, 1))
    }

    // MARK: Every date, and how far ahead to look

    func testEveryPaymentTurnAndOutingByDate() {
        let items = HomeComingUp.all(jamiyas: [jamiya()], lammahs: [outing(on: bh(2027, 1, 8))], me: "sara", now: bh(2026, 12, 31, 12))
        XCTAssertEqual(items.map(\.title), ["Pay BHD 50", "Beach day", "Your turn, BHD 150", "Pay BHD 50"])
        XCTAssertEqual(items.map(\.date), [bh(2027, 1, 1), bh(2027, 1, 8), bh(2027, 2, 1), bh(2027, 3, 1)])
        XCTAssertEqual(items.map(\.kind), [.payment, .outing, .turn, .payment])
        XCTAssertEqual(Set(items.map(\.id)).count, 4, "every row has its own id")
    }

    func testRangesIncludeTodayAndTheirLastDay() {
        let now = bh(2026, 12, 31, 12)
        func last(_ range: ComingUpRange, _ day: Date, _ after: Date) {
            XCTAssertTrue(range.contains(bh(2026, 12, 31), now: now), "today, also when it's already noon")
            XCTAssertTrue(range.contains(day, now: now), range.rawValue)
            XCTAssertFalse(range.contains(after, now: now), range.rawValue)
        }
        last(.week, bh(2027, 1, 7, 20), bh(2027, 1, 8))
        last(.twoWeeks, bh(2027, 1, 14, 20), bh(2027, 1, 15))
        last(.month, bh(2027, 1, 30, 20), bh(2027, 1, 31))
        last(.quarter, bh(2027, 3, 31, 20), bh(2027, 4, 1))
        XCTAssertFalse(ComingUpRange.week.contains(bh(2026, 12, 30), now: now))
    }

    func testSkipsARoundPaidEarly() {
        var paid = jamiya()
        paid.payments = ["p": JamiyaPayment(id: "p", kind: .share, round: 2, memberId: "huda", payerId: "huda", receiverId: "sara",
                                            method: .cash, status: .confirmed, sentAt: bh(2026, 12, 30))]
        let items = HomeComingUp.all(jamiyas: [paid], lammahs: [], me: "huda", now: bh(2026, 12, 31))
        XCTAssertEqual(items.map(\.title), ["Pay BHD 50", "Your turn, BHD 150"])
        XCTAssertEqual(items.map(\.date), [bh(2027, 1, 1), bh(2027, 3, 1)], "February is already paid")
    }

    func testActivityFilters() {
        let row = HomeActivity(jamiya: jamiya(), me: "sara")
        XCTAssertEqual(ActivityFilter.allCases.filter { $0.keeps(row, in: .needsYou) }, [.all, .jamiya, .needsYou])
        XCTAssertEqual(ActivityFilter.allCases.map(\.rawValue),
                       ["All", "Jam'iya", "Qattah", "Lammah", "Needs you", "In progress", "Completed"])
    }

    func testNothingWithoutDatesAhead() {
        var invited = jamiya(.waiting)
        invited.invitedIds = ["sara"]
        XCTAssertTrue(HomeComingUp.all(jamiyas: [invited, jamiya(.completed)], lammahs: [], me: "sara", now: bh(2026, 12, 31)).isEmpty)
        XCTAssertEqual(HomeComingUp.all(jamiyas: [jamiya(.waiting)], lammahs: [], me: "sara", now: bh(2026, 12, 31)).map(\.title), ["First round"])
    }
}
