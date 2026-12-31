// QattahJoiningTests.swift
// Joining a Qattah with a code: which ones allow it, and that nothing else changes.

import XCTest
@testable import Benah

final class QattahJoiningTests: XCTestCase {
    private func qattah(_ kind: Qattah.Kind) -> Qattah {
        var q = Qattah(id: "q", title: "Dinner", kind: kind, hostId: "host", participantIds: ["host", "sara"])
        q.joinCode = "Q-7K2Q9"
        if kind == .target { q.target = Money(fils: 50_000) }
        if kind == .itemised {
            q.items = [ReceiptItem(id: "a", name: "Pizza", unitPrice: Money(fils: 4_000), quantity: 2)]
            q.total = Money(fils: 8_000)
        }
        return q
    }

    func testOnlyCollectionsAndPickingReceiptsHaveACode() throws {
        for kind in [Qattah.Kind.target, .flexible, .itemised] {
            var q = qattah(kind)
            XCTAssertEqual(q.openJoinCode, "Q-7K2Q9")
            try q.joinWithCode("noor")
            XCTAssertEqual(q.joinedIds, ["host", "sara", "noor"])
        }
        for kind in [Qattah.Kind.equal, .custom] {
            var q = qattah(kind)
            q.shares = ["host": Money(fils: 1), "sara": Money(fils: 1)]
            XCTAssertNil(q.openJoinCode)
            XCTAssertEqual(q.joinProblem("noor"), .notSupported)
            XCTAssertThrowsError(try q.joinWithCode("noor"))
            XCTAssertEqual(q.participantIds, ["host", "sara"])
        }
    }

    func testOldFinalisedReceiptsAndLammahCostsDoNot() {
        var receipt = qattah(.itemised)
        receipt.shares = ["sara": Money(fils: 8_000)] // shares without picks
        XCTAssertEqual(receipt.joinProblem("noor"), .notSupported)
        var linked = qattah(.flexible)
        linked.linkedLammahId = "l"
        XCTAssertEqual(linked.joinProblem("noor"), .notSupported)
    }

    func testJoiningAfterOthersPaidChangesNothingElse() throws {
        var q = qattah(.itemised)
        let due = try q.choose(["a": ReceiptItem.partsPerPiece], by: "sara")
        q.paid["sara"] = due
        let before = q
        try q.joinWithCode("noor")
        XCTAssertEqual(q.picks, before.picks)
        XCTAssertEqual(q.shares, before.shares)
        XCTAssertEqual(q.paid, before.paid)
        XCTAssertThrowsError(try q.choose(["a": 2 * ReceiptItem.partsPerPiece], by: "noor"), "one is Sara's")
        XCTAssertEqual(try q.choose(["a": ReceiptItem.partsPerPiece], by: "noor"), Money(fils: 4_000))
    }

    func testNobodyIsInItTwice() throws {
        var q = qattah(.flexible)
        XCTAssertEqual(q.joinProblem("sara"), .alreadyIn)
        XCTAssertEqual(q.joinProblem("host"), .alreadyIn)
        q.invitedIds = ["sara"]
        try q.joinWithCode("sara") // the same as accepting
        XCTAssertEqual(q.participantIds, ["host", "sara"])
        XCTAssertTrue(q.invitedIds.isEmpty)
        q.paid["sara"] = Money(fils: 500)
        try q.leave("sara")
        try q.joinWithCode("sara")
        XCTAssertEqual(q.joinedIds, ["host", "sara"])
        XCTAssertEqual(q.paid["sara"], Money(fils: 500))
    }

    func testClosedOrFull() {
        var closed = qattah(.flexible)
        closed.status = .closed
        XCTAssertEqual(closed.joinProblem("noor"), .closed)
        XCTAssertNil(closed.openJoinCode)
        var reached = qattah(.target)
        reached.paid = ["sara": Money(fils: 50_000)]
        XCTAssertEqual(reached.joinProblem("noor"), .closed)
        var full = qattah(.flexible)
        full.participantIds = ["host"] + (1..<Qattah.maximumPeople).map { "p\($0)" }
        XCTAssertEqual(full.joinProblem("noor"), .full)
    }

    /// The host had "Edit people" open while Noor joined with the code.
    func testEditingPeopleKeepsSomeoneWhoJustJoined() throws {
        var q = qattah(.flexible)
        try q.joinWithCode("noor")
        try q.setPeople(["ali"], known: ["host", "sara"])
        XCTAssertEqual(Set(q.participantIds), ["host", "noor", "ali"])
        XCTAssertEqual(q.invitedIds, ["ali"], "Noor had joined already")
    }

    func testOlderQattahsHaveNoCode() throws {
        let json = #"{"id":"q","title":"Gift","kind":"flexible","hostId":"host","participantIds":["host"]}"#
        XCTAssertNil(try JSONDecoder().decode(Qattah.self, from: Data(json.utf8)).joinCode)
    }
}
