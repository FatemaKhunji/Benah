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

    // MARK: - Cash marked as paid by mistake

    func testQattahCashTakenBackLeavesTheHistoryAndTheChart() {
        var cash = payment(.qattah, dinars: 5)
        cash.method = .cash
        let kept = payment(.qattah, dinars: 3)
        var transfer = payment(.qattah, dinars: 4, status: .failed)
        transfer.method = .bankTransfer
        let month = date(2026, 12, 14)
        XCTAssertEqual(PaymentHistory(records: [cash, kept]).total(inMonthOf: month), Money(dinars: 8))

        cash.status = .failed // an admin accepted the report
        let after = PaymentHistory(records: [cash, kept, transfer], received: [cash])
        XCTAssertEqual(Set(after.records.map(\.id)), [kept.id, transfer.id])
        XCTAssertTrue(after.received.isEmpty)
        XCTAssertEqual(after.total(inMonthOf: month), Money(dinars: 3))
        XCTAssertEqual(after.shares(inMonthOf: month).map(\.total), [Money.zero, Money(dinars: 3)])
    }

    func testJamiyaCashTakenBackByAnAdminLeavesBothHistories() {
        func history(_ status: JamiyaPayment.Status, by who: String, method: JamiyaPayment.Method = .cash)
            -> (sent: [PaymentRecord], received: [PaymentRecord]) {
            let when = date(2026, 12, 5)
            let cash = JamiyaPayment(id: "p1", kind: .share, round: 1, memberId: "ali", payerId: "ali", receiverId: "sara",
                                     method: method, status: status, sentAt: when, answeredAt: when, answeredBy: who)
            var jamiya = Jamiya(id: "j", name: "Familia", hostId: "huda", memberIds: ["ali", "sara", "huda"], memberCount: 3,
                                monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1", startDate: when)
            jamiya.payments = [cash.id: cash]
            return (PaymentHistoryViewModel.records(from: jamiya, payer: "ali"),
                    PaymentHistoryViewModel.receivedRecords(from: jamiya, receiver: "sara"))
        }
        let marked = history(.confirmed, by: "sara")
        XCTAssertEqual(marked.sent.map(\.status), [.succeeded])
        XCTAssertEqual(marked.received.count, 1)

        let takenBack = history(.rejected, by: "admin")
        XCTAssertTrue(takenBack.sent.isEmpty)
        XCTAssertTrue(takenBack.received.isEmpty)

        // Sara herself said it didn't arrive, or it was a transfer: Ali still sees it, as Failed.
        XCTAssertEqual(history(.rejected, by: "sara").sent.map(\.status), [.failed])
        XCTAssertEqual(history(.rejected, by: "admin", method: .bankTransfer).sent.map(\.status), [.failed])
    }
}
