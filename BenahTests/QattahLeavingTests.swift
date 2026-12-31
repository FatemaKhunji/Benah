// QattahLeavingTests.swift
// Leaving a collection and undoing it, hiding my amount, undoing a removal, and what the
// people list shows to whom.

import XCTest
@testable import Benah

final class QattahLeavingTests: XCTestCase {
    private func collection(_ kind: Qattah.Kind = .target) -> Qattah {
        var q = Qattah(id: "q", title: "Gift", kind: kind, hostId: "host", participantIds: ["host", "sara", "ali", "noor"])
        q.target = kind == .target ? Money(fils: 30_000) : nil
        q.invitedIds = ["noor"]
        q.paid = ["sara": Money(fils: 5000)]
        return q
    }

    private func split(_ kind: Qattah.Kind = .equal) -> Qattah {
        var q = Qattah(id: "q", title: "Dinner", kind: kind, hostId: "host", participantIds: ["host", "sara", "ali"])
        q.total = Money(fils: 10_000)
        q.shares = Dictionary(uniqueKeysWithValues: zip(q.participantIds, q.total.split(into: 3)))
        q.paid = ["host": q.shares["host"]!]
        return q
    }

    // MARK: Leaving

    func testLeavingKeepsTheMoneyAndUndoRestoresEverything() throws {
        for kind in [Qattah.Kind.target, .flexible] {
            let before = collection(kind)
            var q = before
            try q.leave("sara")
            XCTAssertEqual(q.collected, before.collected)
            XCTAssertEqual(q.fundedPercent, before.fundedPercent)
            XCTAssertEqual(q.givenByLeft, Money(fils: 5000))
            XCTAssertEqual(q.joinedIds, ["host", "ali"])
            XCTAssertEqual(q.everyone, ["host", "ali", "noor"])
            XCTAssertThrowsError(try q.leave("sara"), "only once")
            try q.comeBack("sara")
            XCTAssertEqual(q, before)
            XCTAssertThrowsError(try q.comeBack("sara"))
        }
    }

    func testUndoKeepsWhatChangedMeanwhile() throws {
        var q = collection()
        try q.leave("sara")
        q.paid["ali"] = Money(fils: 1000)
        q.status = .closed
        try q.comeBack("sara")
        XCTAssertEqual(q.paid["ali"], Money(fils: 1000))
        XCTAssertEqual(q.status, .closed)
        XCTAssertTrue(q.joinedIds.contains("sara"))
    }

    func testWhoCanLeave() {
        var q = collection()
        XCTAssertTrue(q.canLeave("sara"))
        XCTAssertFalse(q.canLeave("host"), "the host ends it instead")
        XCTAssertFalse(q.canLeave("noor"), "invited: declines instead")
        XCTAssertFalse(q.canLeave("stranger"))
        q.status = .closed
        XCTAssertFalse(q.canLeave("sara"))
        for kind in [Qattah.Kind.equal, .custom, .itemised] { XCTAssertFalse(split(kind).canLeave("sara"), "\(kind)") }
    }

    func testAWaitingPaymentIsAnsweredFirst() {
        var q = collection()
        q.payments = ["p": QattahPayment(id: "p", payerId: "sara", amount: Money(fils: 1000), method: .cash, sentAt: .now)]
        XCTAssertThrowsError(try q.leave("sara")) { XCTAssertEqual($0 as? Qattah.LeaveError, .paymentWaiting) }
        q.payments?["p"]?.status = .confirmed
        XCTAssertNoThrow(try q.leave("sara"))
    }

    func testSomeoneWhoLeftIsntAskedToCloseAndCantPay() throws {
        var q = collection()
        try q.askToClose()
        XCTAssertEqual(q.stillToAgree, ["sara"])
        try q.leave("sara")
        XCTAssertTrue(q.stillToAgree.isEmpty)
        XCTAssertFalse(q.mustAnswerClose("sara"))
        XCTAssertNoThrow(try q.close())
        var open = collection()
        try open.leave("sara")
        XCTAssertThrowsError(try QattahPaymentService.check(Money(fils: 1), by: "sara", in: open))
    }

    func testTheHostCanInviteThemAgain() throws {
        var q = collection()
        q.paid = [:]
        try q.leave("sara")
        // Changing others keeps who left in the records.
        try q.setPeople(["ali"])
        XCTAssertEqual(q.participantIds, ["host", "sara", "ali"])
        XCTAssertEqual(q.currentIds, ["host", "ali"])
        try q.setPeople(["ali", "sara"])
        XCTAssertTrue(q.isInvited("sara"), "they accept again")
        XCTAssertTrue(q.leftIds.isEmpty)
        XCTAssertEqual(q.participantIds.count, 3, "nobody twice")
    }

    // MARK: Amounts

    func testWhoSeesAnAmount() {
        var q = collection()
        XCTAssertTrue(q.showsAmount(of: "sara", to: "host"))
        XCTAssertFalse(q.showsAmount(of: "sara", to: "ali"), "voluntary: members never see it")
        let collected = q.collected
        q.setHidesAmount(true, for: "sara")
        q.setHidesAmount(true, for: "sara")
        XCTAssertEqual(q.hiddenAmountIds, ["sara"])
        XCTAssertFalse(q.showsAmount(of: "sara", to: "host"))
        XCTAssertTrue(q.showsAmount(of: "sara", to: "sara"), "my own, always")
        XCTAssertTrue(q.showsAmount(of: "ali", to: "host"), "only theirs")
        XCTAssertEqual(q.collected, collected)
        q.setHidesAmount(false, for: "sara")
        XCTAssertTrue(q.showsAmount(of: "sara", to: "host"))
        XCTAssertTrue(split().showsAmount(of: "sara", to: "ali"), "a split shows every share")
        q.setHidesAmount(true, for: "host")
        XCTAssertFalse(q.showsAmount(of: "host", to: "sara"))
        XCTAssertTrue(q.showsAmount(of: "host", to: "host"), "the host's own, always")
    }

    func testLeavingDoesntRevealAHiddenAmount() throws {
        var q = collection()
        q.setHidesAmount(true, for: "sara")
        XCTAssertFalse(q.hidesGivenByLeft)
        try q.leave("sara")
        XCTAssertTrue(q.hidesGivenByLeft)
    }

    // MARK: Removing people

    func testUndoOfARemovalPutsTheSharesBack() throws {
        let before = split()
        var q = before
        try q.setPeople(["ali"])
        let after = q
        XCTAssertEqual(q.shares["ali"], Money(fils: 5000))
        try q.undoPeople(before, after)
        XCTAssertEqual(q, before)
    }

    func testNoUndoOverANewerChange() throws {
        let before = split()
        var after = before
        try after.setPeople(["ali"])
        var paid = after
        paid.paid["ali"] = Money(fils: 5000)
        XCTAssertThrowsError(try paid.undoPeople(before, after))
        var changed = after
        try changed.setPeople(["ali", "noor"])
        XCTAssertThrowsError(try changed.undoPeople(before, after))
    }

    func testRemovingFromACollectionCanOnlyBeUndoneBeforeTheyAccepted() {
        let q = collection()
        XCTAssertTrue(q.canUndoRemoving(["noor"]), "still only invited")
        XCTAssertFalse(q.canUndoRemoving(["ali"]), "had accepted: needs a new invitation")
        XCTAssertTrue(split().canUndoRemoving(["ali"]))
    }

    func testNobodyIsRemovedWhileTheirPaymentWaits() {
        var q = split()
        q.payments = ["p": QattahPayment(id: "p", payerId: "sara", amount: Money(fils: 1000), method: .cash, sentAt: .now)]
        XCTAssertThrowsError(try q.setPeople(["ali"])) { XCTAssertEqual($0 as? Qattah.PeopleError, .paymentWaiting) }
        XCTAssertNoThrow(try q.setPeople(["sara"]))
    }

    // MARK: Older documents

    func testOlderQattahsHaveNobodyWhoLeft() throws {
        let old = #"{"id":"q","title":"Gift","kind":"target","hostId":"host","participantIds":["host","sara"]}"#
        let q = try JSONDecoder().decode(Qattah.self, from: Data(old.utf8))
        XCTAssertTrue(q.leftIds.isEmpty && q.hiddenAmountIds.isEmpty)
        XCTAssertEqual(q.currentIds, ["host", "sara"])
    }
}
