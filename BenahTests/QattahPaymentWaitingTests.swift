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

    // MARK: Receipt (items each person had)

    private func receipt() -> Qattah {
        var q = Qattah(id: "r", title: "Lunch", kind: .itemised, hostId: "host", participantIds: ["host", "bob"])
        q.items = [ReceiptItem(id: "a", name: "Pizza", unitPrice: Money(fils: 3000)),
                   ReceiptItem(id: "b", name: "Juice", unitPrice: Money(fils: 1000))]
        q.total = Money(fils: 4000)
        return q
    }

    func testReceiptPaymentSavesTheChoiceButNotPaid() throws {
        var q = receipt()
        let pizza = ["a": ReceiptItem.partsPerPiece]
        try QattahPaymentService.prepareSend(Money(fils: 3000), for: pizza, by: "bob", in: &q)
        XCTAssertEqual(q.picks["bob"], pizza)
        XCTAssertEqual(q.shares["bob"], Money(fils: 3000))
        XCTAssertNil(q.paid["bob"])
    }

    func testReceiptPaymentMustBeWhatTheChoiceCosts() {
        var q = receipt()
        XCTAssertThrowsError(try QattahPaymentService.prepareSend(
            Money(fils: 1000), for: ["a": ReceiptItem.partsPerPiece], by: "bob", in: &q))
    }

    func testReceiptPaymentNeedsAChoice() {
        var q = receipt()
        XCTAssertThrowsError(try QattahPaymentService.prepareSend(Money(fils: 1000), for: [:], by: "bob", in: &q))
    }

    func testHostCannotRecordAReceiptPayment() {
        var q = receipt()
        XCTAssertThrowsError(try QattahPaymentService.prepareSend(
            Money(fils: 3000), for: ["a": ReceiptItem.partsPerPiece], by: "host", in: &q))
    }
}

/// The admin who took a report about a Qattah payment decides it (31 Dec, Sarah).
final class QattahAdminDecisionTests: XCTestCase {
    private func split(with payment: QattahPayment) -> Qattah {
        var q = Qattah(id: "q", title: "Dinner", kind: .equal, hostId: "host", participantIds: ["host", "bob"])
        q.total = Money(dinars: 20)
        q.shares = ["host": Money(dinars: 10), "bob": Money(dinars: 10)]
        q.paid = ["host": Money(dinars: 10)]
        q.payments = [payment.id: payment]
        return q
    }
    private let payment = QattahPayment(id: "p1", payerId: "bob", amount: Money(dinars: 10), method: .benefitPay,
                                        status: .sent, sentAt: .now)

    func testReceivedCountsAsPaid() throws {
        var q = split(with: payment)
        try AdminService.decidingQattah("p1", received: true, by: "admin", at: .now, in: &q)
        XCTAssertEqual(q.payments?["p1"]?.status, .confirmed)
        XCTAssertEqual(q.payments?["p1"]?.answeredBy, "admin")
        XCTAssertEqual(q.paid["bob"], Money(dinars: 10))
        XCTAssertEqual(q.lastPaymentId, "p1")
    }

    func testNotReceivedChangesOnlyTheAnswer() throws {
        var q = split(with: payment)
        try AdminService.decidingQattah("p1", received: false, by: "admin", at: .now, in: &q)
        XCTAssertEqual(q.payments?["p1"]?.status, .rejected)
        XCTAssertNil(q.paid["bob"])
    }

    func testTheHostOrPayerCannotDecideAsAdmin() {
        let q = split(with: payment)
        XCTAssertFalse(AdminService.canDecide(payment, in: q, admin: "host"))
        XCTAssertFalse(AdminService.canDecide(payment, in: q, admin: "bob"))
        XCTAssertTrue(AdminService.canDecide(payment, in: q, admin: "admin"))
    }
}
