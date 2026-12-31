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
        for (who, can) in [("host", false), ("bob", false), ("admin", true)] {
            XCTAssertEqual(q.canMark(payment, received: true, admin: who, reporter: "bob"), can, who)
            XCTAssertEqual(q.canMark(payment, received: false, admin: who, reporter: "bob"), can, who)
        }
    }

    // MARK: Changing a wrong answer (31 Dec)

    private func answered(_ status: QattahPayment.Status, by who: String = "host") -> QattahPayment {
        var p = payment
        p.status = status; p.answeredBy = who; p.answeredAt = .now
        return p
    }
    private func fullyPaid(by who: String = "host") -> Qattah {
        var q = split(with: answered(.confirmed, by: who))
        q.paid["bob"] = Money(dinars: 10)
        q.status = .closed
        return q
    }

    func testNotReceivedCanBecomeReceivedOnce() throws {
        var q = split(with: answered(.rejected))
        // Or the admin agrees with the host: it stays not received, and that's final too.
        var kept = q
        try AdminService.decidingQattah("p1", received: false, by: "admin", reporter: "bob", at: .now, in: &kept)
        XCTAssertTrue(kept.decidedByBenah(try XCTUnwrap(kept.payments?["p1"])))
        XCTAssertNil(kept.paid["bob"])
        XCTAssertThrowsError(try AdminService.decidingQattah("p1", received: true, by: "admin2", reporter: "bob", at: .now, in: &kept))
        try AdminService.decidingQattah("p1", received: true, by: "admin", reporter: "bob", at: .now, in: &q)
        XCTAssertEqual(q.paid["bob"], Money(dinars: 10))
        // The admin's answer is final, also for the host's report.
        XCTAssertThrowsError(try AdminService.decidingQattah("p1", received: false, by: "admin2", reporter: "host", at: .now, in: &q))
    }

    func testNotReceivedStaysWhenItWouldCountTwice() {
        var q = split(with: answered(.rejected))
        q.payments?["p2"] = QattahPayment(id: "p2", payerId: "bob", amount: Money(dinars: 10), method: .cash,
                                          sentAt: payment.sentAt.addingTimeInterval(60))
        XCTAssertFalse(q.canMark(answered(.rejected), received: true, admin: "admin", reporter: "bob"))
        q.payments?["p2"] = nil
        XCTAssertTrue(q.canMark(answered(.rejected), received: true, admin: "admin", reporter: "bob"))
        q.paid["bob"] = Money(dinars: 10) // the host marked them as paid since
        XCTAssertFalse(q.canMark(answered(.rejected), received: true, admin: "admin", reporter: "bob"))
    }

    func testConfirmedByMistakeOpensItAgain() throws {
        var q = fullyPaid()
        q.hiddenFor = ["bob", "sara"]
        XCTAssertFalse(q.canMark(answered(.confirmed), received: false, admin: "admin", reporter: "bob"))
        try AdminService.decidingQattah("p1", received: false, by: "admin", reporter: "host", at: .now, in: &q)
        XCTAssertNil(q.paid["bob"])
        XCTAssertEqual(q.status, .open)
        XCTAssertEqual(q.hiddenFor, ["sara"])
        XCTAssertEqual(q.stillToRecord("bob"), Money(dinars: 10))
    }

    func testAClosedCollectionStaysClosed() throws {
        var q = fullyPaid()
        q.kind = .flexible
        q.shares = [:]
        try AdminService.decidingQattah("p1", received: false, by: "admin", reporter: "host", at: .now, in: &q)
        XCTAssertEqual(q.status, .closed)
    }

    func testMarkedAsPaidByMistake() throws {
        var q = fullyPaid()
        q.payments = nil
        var receipt = PaymentRecord(id: "r1", payerId: "bob", amount: Money(dinars: 10), method: .cash, module: .qattah,
                                    groupId: "q", status: .succeeded, recordedBy: "host")
        XCTAssertFalse(q.canMarkNotPaid(receipt, admin: "admin", reporter: "bob"))
        XCTAssertFalse(q.canMarkNotPaid(receipt, admin: "host", reporter: "host"))
        try AdminService.markingNotPaid(&receipt, by: "admin", reporter: "host", in: &q)
        XCTAssertEqual(receipt.status, .failed)
        XCTAssertNil(q.paid["bob"])
        XCTAssertEqual(q.status, .open)
        XCTAssertThrowsError(try AdminService.markingNotPaid(&receipt, by: "admin", reporter: "host", in: &q))
    }

    /// 31 Dec, Sarah: marked as paid, reported, changed to not paid, marked again, several times. The last
    /// receipt was never saved, and it can still be reported and taken back.
    func testAPaidMarkWithoutAReceiptCanStillBeTakenBack() throws {
        var q = fullyPaid()
        q.payments = nil
        var saved: [PaymentRecord] = []
        for i in 1...3 {
            var receipt = UnsavedCash(id: "r\(i)", hostId: "host", qattahId: "q", userId: "bob", amount: Money(dinars: 10)).receipt
            XCTAssertEqual(q.paidWithoutReceipt("bob", receipts: saved.filter { $0.status == .succeeded }), Money(dinars: 10))
            XCTAssertEqual(q.paidWithoutReceipt("bob", receipts: [receipt]), .zero)
            try AdminService.markingNotPaid(&receipt, by: "admin", reporter: "host", in: &q)
            saved.append(receipt)
            XCTAssertEqual(q.paidWithoutReceipt("bob", receipts: []), .zero, "not paid, nothing to report")
            q.paid["bob"] = Money(dinars: 10)
            q.status = .closed
        }
    }

    func testAConfirmedPaymentShowsEvenIfItsReceiptIsNotFound() {
        let q = fullyPaid()
        let shown = q.confirmedPayments(of: "bob", notIn: [])
        XCTAssertEqual(shown.map(\.id), ["p1"])
        XCTAssertEqual(q.paidWithoutReceipt("bob", receipts: shown), .zero)
        XCTAssertTrue(q.confirmedPayments(of: "bob", notIn: shown).isEmpty)
    }

    @MainActor func testAnUnsavedReceiptWaitsOnThePhone() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "unsavedCashTests"))
        defaults.removePersistentDomain(forName: "unsavedCashTests")
        let cash = UnsavedCash(id: "r1", hostId: "host", qattahId: "q", userId: "bob", amount: Money(dinars: 10))
        UnsavedCash.keep(cash, defaults: defaults)
        UnsavedCash.keep(cash, defaults: defaults)
        XCTAssertEqual(UnsavedCash.all(hostId: "host", defaults: defaults), [cash])
        XCTAssertTrue(UnsavedCash.all(hostId: "someone", defaults: defaults).isEmpty)
        UnsavedCash.forget(cash, defaults: defaults)
        XCTAssertTrue(UnsavedCash.all(hostId: "host", defaults: defaults).isEmpty)
    }

    func testReasonsFitThePayment() {
        XCTAssertEqual(ReportReason.forQattahPayment(.sent, byHost: false).first, ReportReason.paidNotConfirmed)
        XCTAssertEqual(ReportReason.forQattahPayment(.rejected, byHost: false).first, ReportReason.saidNotReceived)
        XCTAssertEqual(ReportReason.forQattahPayment(.confirmed, byHost: true).first, ReportReason.markedByMistake)
    }
}
