// QattahPeopleTests.swift
// Invitations to a collection, changing who is in a Qattah, and what can be typed as money.

import XCTest
@testable import Benah

final class QattahPeopleTests: XCTestCase {
    private func qattah(_ kind: Qattah.Kind, people: [String] = ["host", "sara", "ali"], invited: [String] = []) -> Qattah {
        var q = Qattah(id: "q", title: "Dinner", kind: kind, hostId: "host", participantIds: people)
        q.invitedIds = invited
        return q
    }

    private func equalSplit() -> Qattah {
        var q = qattah(.equal)
        q.total = Money(fils: 10_000)
        q.shares = Dictionary(uniqueKeysWithValues: zip(q.participantIds, q.total.split(into: 3)))
        q.paid["host"] = q.shares["host"]
        return q
    }

    // MARK: Invitations

    func testAcceptingAndDeclining() throws {
        var q = qattah(.target, invited: ["sara", "ali"])
        XCTAssertTrue(q.isInvited("sara"))
        XCTAssertEqual(q.peopleCounted, ["host"], "invited people don't count yet")
        try q.acceptInvitation("sara")
        XCTAssertEqual(q.joinedIds, ["host", "sara"])
        XCTAssertThrowsError(try q.acceptInvitation("sara"), "already answered")
        try q.declineInvitation("ali")
        XCTAssertEqual(q.participantIds, ["host", "sara"])
        XCTAssertTrue(q.invitedIds.isEmpty)
        XCTAssertThrowsError(try q.declineInvitation("sara"), "she already joined")
    }

    func testAClosedCollectionCannotBeJoined() {
        var q = qattah(.flexible, invited: ["sara"])
        q.status = .closed
        XCTAssertFalse(q.isInvited("sara"))
        XCTAssertThrowsError(try q.acceptInvitation("sara"))
    }

    func testQattahsSavedBeforeInvitationsHaveNobodyInvited() throws {
        let json = #"{"id":"q","title":"Gift","kind":"flexible","hostId":"host","participantIds":["host","sara"]}"#
        let q = try JSONDecoder().decode(Qattah.self, from: Data(json.utf8))
        XCTAssertTrue(q.invitedIds.isEmpty)
        XCTAssertEqual(q.joinedIds, ["host", "sara"])
    }

    // MARK: Changing the people

    func testAnEqualSplitIsDividedAgain() throws {
        var q = equalSplit()
        try q.setPeople(["sara"])
        XCTAssertEqual(q.participantIds, ["host", "sara"])
        XCTAssertEqual(q.shares, ["host": Money(fils: 5000), "sara": Money(fils: 5000)])
        XCTAssertEqual(q.paid, ["host": Money(fils: 5000)], "the host's part stays paid")
        try q.setPeople(["noor", "sara", "ali"])
        XCTAssertEqual(q.participantIds, ["host", "sara", "noor", "ali"], "those who stay keep their place")
        XCTAssertEqual(q.shares.values.reduce(.zero, +), q.total)
    }

    func testNobodyChangesOnceSomeonePaid() {
        var q = equalSplit()
        q.paid["sara"] = Money(fils: 100)
        XCTAssertFalse(q.canEditPeople)
        XCTAssertThrowsError(try q.setPeople(["sara", "ali", "noor"])) {
            XCTAssertEqual($0 as? Qattah.PeopleError, .someonePaid)
        }
    }

    func testACustomSplitMustStillAddUp() throws {
        var q = qattah(.custom)
        q.total = Money(fils: 9000)
        q.shares = ["host": Money(fils: 3000), "sara": Money(fils: 3000), "ali": Money(fils: 3000)]
        q.paid = ["host": Money(fils: 3000)]
        let short = ["host": Money(fils: 3000), "sara": Money(fils: 3000)]
        XCTAssertThrowsError(try q.setPeople(["sara"], customShares: short)) {
            XCTAssertEqual($0 as? Qattah.PeopleError, .notBalanced)
        }
        XCTAssertThrowsError(try q.setPeople(["sara"]), "amounts are needed")
        try q.setPeople(["sara"], customShares: ["host": Money(fils: 4000), "sara": Money(fils: 5000)])
        XCTAssertEqual(q.paid["host"], Money(fils: 4000))
    }

    func testPeopleAddedToACollectionAreInvited() throws {
        var q = qattah(.target, invited: ["ali"])
        try q.setPeople(["sara", "ali", "noor"])
        XCTAssertEqual(q.invitedIds, ["ali", "noor"])
        XCTAssertEqual(q.joinedIds, ["host", "sara"])
        try q.setPeople(["sara"])
        XCTAssertTrue(q.invitedIds.isEmpty)
    }

    func testHowManyPeople() {
        var q = equalSplit()
        XCTAssertThrowsError(try q.setPeople([])) { XCTAssertEqual($0 as? Qattah.PeopleError, .tooFew) }
        XCTAssertThrowsError(try q.setPeople((1...50).map { "p\($0)" })) {
            XCTAssertEqual($0 as? Qattah.PeopleError, .tooMany)
        }
        XCTAssertNoThrow(try q.setPeople((1...49).map { "p\($0)" }))
    }

    func testLammahCostsAndClosedOnesStayAsTheyAre() {
        var q = equalSplit()
        q.linkedLammahId = "l"
        XCTAssertFalse(q.canEditPeople)
        q.linkedLammahId = nil
        q.status = .closed
        XCTAssertFalse(q.canEditPeople)
    }

    // MARK: Typing money

    func testOnlyMoneyCanBeTyped() {
        let cases = [
            "abc": "", "12abc": "12", "-5": "5", "12.3456": "12.345", "12,5": "12.5", "1,234.5": "1234.5",
            "BHD 7.250": "7.250", "٢٫٥": "2.5", "1.2.3": "1.23", ".5": "0.5", ".": "0.", "007": "7",
            "0": "0", "00": "0", "0.050": "0.050", "123456": "12345", " 9 ": "9", "": "",
        ]
        for (typed, expected) in cases {
            XCTAssertEqual(MoneyTyping.clean(typed), expected, "typed \(typed)")
            XCTAssertEqual(MoneyTyping.clean(expected), expected, "cleaning twice changes nothing")
        }
    }

    func testOnlyDigitsInTheMobileNumber() {
        for (typed, expected) in ["39a12b3456": "39123456", "391234567": "39123456", "+973 3912 3456": "97339123456",
                                  "00973 39123456": "0097339123456", "٣٩١٢٣٤٥٦": "39123456", "abc": ""] {
            XCTAssertEqual(PhoneTyping.clean(typed), expected, "typed \(typed)")
        }
    }

    // MARK: The form

    @MainActor
    func testNamesAndItemsAreChecked() async {
        func problem(_ name: String) -> String? { QattahSetupViewModel.nameProblem(name, what: "it", most: 40) }
        XCTAssertNil(problem("Dinner 2"))
        XCTAssertNil(problem("عشاء"))
        XCTAssertNotNil(problem("   "))
        XCTAssertNotNil(problem("..."))
        XCTAssertNil(problem(String(repeating: "a", count: 40)))
        XCTAssertNotNil(problem(String(repeating: "a", count: 41)))

        var item = QattahSetupViewModel.DraftItem(id: "a", name: "Tea", quantity: 1, priceText: "0.500")
        XCTAssertNil(QattahSetupViewModel.problem(with: item))
        item.priceText = "0"
        XCTAssertNotNil(QattahSetupViewModel.problem(with: item))
        item.priceText = "5000"
        item.quantity = 3
        XCTAssertNotNil(QattahSetupViewModel.problem(with: item), "one line over the limit")
    }
}
