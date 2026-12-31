// PaymentHistoryTests.swift
// Checks the payment history sums: which payments count, and which month
// each one belongs to.

import XCTest
@testable import Benah

final class PaymentHistoryTests: XCTestCase {

    /// A payment made at a moment given in Bahrain time.
    private func payment(_ module: Module = .jamiya, dinars: Int,
                         status: PaymentRecord.Status = .succeeded,
                         year: Int = 2026, month: Int = 12, day: Int = 5, hour: Int = 12) -> PaymentRecord {
        let date = BenahTime.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
        return PaymentRecord(id: UUID().uuidString, payerId: "u1", amount: Money(dinars: dinars),
                             method: .card, module: module, groupId: "g1", round: nil,
                             status: status, createdAt: date)
    }

    func testTotalCountsOnlySucceededPayments() {
        let history = PaymentHistory(records: [
            payment(dinars: 10),
            payment(dinars: 5, status: .failed),
            payment(dinars: 7, status: .processing)
        ])
        let december = BenahTime.calendar.date(from: DateComponents(year: 2026, month: 12, day: 14))!
        XCTAssertEqual(history.total(inMonthOf: december), Money(dinars: 10))
    }
    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func testPaymentJustAfterMidnightInBahrainCountsInThatMonth() {
        // 1:30 AM on 1 December in Bahrain is still 30 November in UTC.
        let history = PaymentHistory(records: [payment(dinars: 8, month: 12, day: 1, hour: 1)])
        XCTAssertEqual(history.total(inMonthOf: date(2026, 12, 14)), Money(dinars: 8))
        XCTAssertEqual(history.total(inMonthOf: date(2026, 11, 20)), Money.zero)
    }

    func testEmptyHistoryGivesZeros() {
        let history = PaymentHistory(records: [])
        XCTAssertEqual(history.total(inMonthOf: date(2026, 12, 14)), Money.zero)
        XCTAssertEqual(history.shares(inMonthOf: date(2026, 12, 14)).map(\.total),
                       [Money.zero, Money.zero])
    }

    func testSharesHaveJamiyaAndQattahButNotLammah() {
        let history = PaymentHistory(records: [
            payment(.jamiya, dinars: 6),
            payment(.qattah, dinars: 4)
        ])
        let shares = history.shares(inMonthOf: date(2026, 12, 14))
        XCTAssertEqual(shares.map(\.module), [.jamiya, .qattah])
        XCTAssertEqual(shares.map(\.total), [Money(dinars: 6), Money(dinars: 4)])
    }

    func testMonthTotalsReturnsRequestedCountWithZeros() {
        let history = PaymentHistory(records: [
            payment(dinars: 10, month: 12),
            payment(dinars: 3, month: 10)
        ])
        let months = history.monthTotals(endingAt: date(2026, 12, 14), count: 6)
        XCTAssertEqual(months.count, 6)
        XCTAssertEqual(months.first?.monthStart, date(2026, 7, 1))
        XCTAssertEqual(months.map(\.total),
                       [Money.zero, Money.zero, Money.zero, Money(dinars: 3), Money.zero, Money(dinars: 10)])
    }

    func testPaymentsFilterByModuleAndStatusNewestFirst() {
        let early = payment(.jamiya, dinars: 1, day: 2)
        let late = payment(.jamiya, dinars: 2, day: 9)
        let other = payment(.qattah, dinars: 3, day: 5)
        let failed = payment(.jamiya, dinars: 4, status: .failed, day: 6)
        let history = PaymentHistory(records: [early, other, late, failed])
        let month = date(2026, 12, 14)
        XCTAssertEqual(history.payments(inMonthOf: month, module: .jamiya, status: nil).map(\.id),
                       [late.id, failed.id, early.id])
        XCTAssertEqual(history.payments(inMonthOf: month, module: nil, status: .failed).map(\.id),
                       [failed.id])
    }

    func testLammahPaymentsAreLeftOut() {
        let history = PaymentHistory(records: [payment(.lammah, dinars: 9), payment(.qattah, dinars: 2)])
        XCTAssertEqual(history.records.count, 1)
        XCTAssertEqual(history.total(inMonthOf: date(2026, 12, 14)), Money(dinars: 2))
    }

    func testReceivedPaymentsShowInTheListButNeverInTheTotal() {
        let sent = payment(.qattah, dinars: 5, day: 3)
        let got = payment(.qattah, dinars: 8, day: 7)
        let history = PaymentHistory(records: [sent], received: [got])
        let month = date(2026, 12, 14)
        XCTAssertEqual(history.total(inMonthOf: month), Money(dinars: 5))
        XCTAssertEqual(history.entries(inMonthOf: month, module: nil, status: nil, direction: nil).map(\.record.id),
                       [got.id, sent.id])
    }

    func testDirectionFilterSeparatesSentAndReceived() {
        let sent = payment(.jamiya, dinars: 5, day: 3)
        let got = payment(.jamiya, dinars: 8, day: 7)
        let history = PaymentHistory(records: [sent], received: [got])
        let month = date(2026, 12, 14)
        XCTAssertEqual(history.entries(inMonthOf: month, module: nil, status: nil, direction: .sent).map(\.direction),
                       [.sent])
        XCTAssertEqual(history.entries(inMonthOf: month, module: nil, status: nil, direction: .received).map(\.direction),
                       [.received])
        XCTAssertTrue(history.entries(inMonthOf: month, module: nil, status: .failed, direction: .received).isEmpty)
    }
}
