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

    // MARK: Marked as paid in cash by the host

    func testCashIsExactlyWhatTheyStillOwe() throws {
        var q = split()
        q.paid["bob"] = Money(dinars: 4)
        XCTAssertThrowsError(try QattahPaymentService.applyCash(Money(dinars: 10), from: "bob", by: "host", to: &q),
                             "the host saw an older amount")
        XCTAssertEqual(q.paid["bob"], Money(dinars: 4))
        try QattahPaymentService.applyCash(Money(dinars: 6), from: "bob", by: "host", to: &q)
        XCTAssertEqual(q.paid["bob"], Money(dinars: 10))
        XCTAssertThrowsError(try QattahPaymentService.applyCash(Money(dinars: 6), from: "bob", by: "host", to: &q),
                             "a second phone of the host can't add it again")
    }

    func testCashDoesntReplaceAPaymentTheyRecorded() {
        var q = split()
        q.payments = ["p": sent("p", by: "bob", 10)]
        XCTAssertThrowsError(try QattahPaymentService.applyCash(Money(dinars: 10), from: "bob", by: "host", to: &q)) {
            guard case QattahPaymentError.memberRecorded = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertNil(q.paid["bob"], "the host can still confirm what they recorded")
    }

    func testWhoAndWhenCashCanBeMarked() {
        let ten = Money(dinars: 10)
        var q = split()
        XCTAssertThrowsError(try QattahPaymentService.applyCash(ten, from: "carol", by: "bob", to: &q), "not the host")
        XCTAssertThrowsError(try QattahPaymentService.applyCash(ten, from: "host", by: "host", to: &q), "the host themselves")
        XCTAssertThrowsError(try QattahPaymentService.applyCash(ten, from: "zed", by: "host", to: &q), "not in it")
        q.status = .closed
        XCTAssertThrowsError(try QattahPaymentService.applyCash(ten, from: "bob", by: "host", to: &q), "closed")
        XCTAssertNil(q.paid["bob"])
    }

    // MARK: Changing the people while a payment waits

    func testAddingSomeoneCantMakeAWaitingPaymentTooBig() throws {
        var q = split()
        q.payments = ["p": sent("p", by: "bob", 10)]
        XCTAssertThrowsError(try q.setPeople(["bob", "carol", "dana"])) {
            XCTAssertEqual($0 as? Qattah.PeopleError, .paymentToCheck)
        }
        XCTAssertEqual(q.shares["bob"], Money(dinars: 10), "nothing changed")
        // Fewer people: everyone owes more, so what waits still fits.
        try q.setPeople(["bob"])
        XCTAssertEqual(q.shares["bob"], Money(dinars: 15))
        // Answered: people can be added again.
        q.payments?["p"]?.status = .rejected
        XCTAssertNoThrow(try q.setPeople(["bob", "carol", "dana"]))
    }

    func testUndoCantMakeAWaitingPaymentTooBig() throws {
        let before = split()
        var q = before
        try q.setPeople(["bob"])
        let after = q
        q.payments = ["p": sent("p", by: "bob", 15)] // the new, higher share
        XCTAssertThrowsError(try q.undoPeople(before, after)) {
            XCTAssertEqual($0 as? Qattah.PeopleError, .paymentToCheck)
        }
    }
}
