// QattahPaymentWaitingTests.swift
// Payments the host checks: what a member may record, what is still to pay while one waits,
// and that a Qattah can't be closed with a payment waiting.

import XCTest
@testable import Benah

final class QattahPaymentWaitingTests: XCTestCase {
    private func split() -> Qattah {
        var q = Qattah(id: "q", title: "Dinner", kind: .equal, hostId: "host", participantIds: ["host", "bob", "carol"])
        q.total = Money(dinars: 30)
        q.shares = ["host": Money(dinars: 10), "bob": Money(dinars: 10), "carol": Money(dinars: 10)]
        q.paid = ["host": Money(dinars: 10)]
        return q
    }

    private func sent(_ id: String, by payer: String, _ dinars: Int, status: QattahPayment.Status = .sent) -> QattahPayment {
        QattahPayment(id: id, payerId: payer, amount: Money(dinars: dinars), method: .cash, status: status, sentAt: .now)
    }

    func testWaitingPaymentDoesNotCountAsPaid() {
        var q = split()
        q.payments = ["p1": sent("p1", by: "bob", 10)]
        XCTAssertFalse(q.hasPaid("bob"))
        XCTAssertEqual(q.collected, Money(dinars: 10))
        XCTAssertNotNil(q.waitingPayment(of: "bob"))
    }

    func testWhatIsStillToRecordLeavesOutTheWaitingPayment() {
        var q = split()
        XCTAssertEqual(q.stillToRecord("bob"), Money(dinars: 10))
        q.payments = ["p1": sent("p1", by: "bob", 4)]
        XCTAssertEqual(q.stillToRecord("bob"), Money(dinars: 6))
    }

    func testMemberCanRecordTheirShareButNotMore() throws {
        let q = split()
        XCTAssertNoThrow(try QattahPaymentService.checkSend(Money(dinars: 10), by: "bob", in: q))
        XCTAssertThrowsError(try QattahPaymentService.checkSend(Money(dinars: 11), by: "bob", in: q))
    }

    func testOnlyOneWaitingPaymentPerPerson() {
        var q = split()
        q.payments = ["p1": sent("p1", by: "bob", 5)]
        XCTAssertThrowsError(try QattahPaymentService.checkSend(Money(dinars: 5), by: "bob", in: q))
        XCTAssertNoThrow(try QattahPaymentService.checkSend(Money(dinars: 10), by: "carol", in: q))
    }

    func testHostCannotRecordAPaymentForThemselves() {
        XCTAssertThrowsError(try QattahPaymentService.checkSend(Money(dinars: 1), by: "host", in: split()))
    }

    func testClosedQattahRefusesAPayment() {
        var q = split()
        q.status = .closed
        XCTAssertThrowsError(try QattahPaymentService.checkSend(Money(dinars: 10), by: "bob", in: q))
    }

    func testRefusedPaymentCanBeRecordedAgain() {
        var q = split()
        q.payments = ["p1": sent("p1", by: "bob", 10, status: .rejected)]
        XCTAssertNotNil(q.refusedPayment(of: "bob"))
        XCTAssertNil(q.waitingPayment(of: "bob"))
        XCTAssertNoThrow(try QattahPaymentService.checkSend(Money(dinars: 10), by: "bob", in: q))
    }

    func testCannotCloseWhileAPaymentWaits() {
        var q = split()
        q.payments = ["p1": sent("p1", by: "bob", 10)]
        XCTAssertThrowsError(try q.close())
    }
}
