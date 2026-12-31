// YourGroupsTests.swift
// Task H5 · Your groups (Sarah Aljannusani).
// Checks the rules for a group's name and the "1 person / 2 people" text.
// These run without Firebase: press ⌘U in Xcode.

import XCTest
@testable import Benah

final class YourGroupsTests: XCTestCase {
    private let family = SavedGroup(id: "g1", name: "Family", personIds: ["a", "b"])
    private let uni = SavedGroup(id: "g2", name: "Uni friends", personIds: ["c"])

    // MARK: - Name

    func testEmptyNameIsNotAllowed() {
        XCTAssertEqual(YourGroupsViewModel.nameError("", existing: []), "Give the list a name.")
        XCTAssertEqual(YourGroupsViewModel.nameError("    ", existing: []), "Give the list a name.")
    }

    func testGoodNameIsAllowed() {
        XCTAssertNil(YourGroupsViewModel.nameError("Cousins", existing: [family, uni]))
    }

    func testSpacesAroundTheNameAreRemoved() {
        XCTAssertEqual(YourGroupsViewModel.cleanName("  Family  "), "Family")
    }

    func testNameTooLong() {
        let long = String(repeating: "a", count: YourGroupsViewModel.maxNameLength + 1)
        XCTAssertNotNil(YourGroupsViewModel.nameError(long, existing: []))
        let justRight = String(repeating: "a", count: YourGroupsViewModel.maxNameLength)
        XCTAssertNil(YourGroupsViewModel.nameError(justRight, existing: []))
    }

    func testSameNameTwiceIsNotAllowed() {
        XCTAssertEqual(YourGroupsViewModel.nameError("Family", existing: [family]),
                       "You already have a list called Family.")
    }

    func testSameNameIgnoresCapitalsAndSpaces() {
        XCTAssertNotNil(YourGroupsViewModel.nameError("uni FRIENDS", existing: [uni]))
        XCTAssertNotNil(YourGroupsViewModel.nameError("  family ", existing: [family]))
    }

    func testEditingAGroupCanKeepItsOwnName() {
        // Saving "Family" while editing Family itself is fine…
        XCTAssertNil(YourGroupsViewModel.nameError("Family", existing: [family, uni], editing: "g1"))
        // …but renaming Uni friends to Family is not.
        XCTAssertNotNil(YourGroupsViewModel.nameError("Family", existing: [family, uni], editing: "g2"))
    }

    // MARK: - Count text

    func testCountText() {
        XCTAssertEqual(uni.countText, "1 person")
        XCTAssertEqual(family.countText, "2 people")
        XCTAssertEqual(SavedGroup(id: "g3", name: "Empty", personIds: []).countText, "0 people")
    }
}

// MARK: - Your lists: same people twice, and the names after the rename

final class YourListsTests: XCTestCase {
    private let family = SavedGroup(id: "g1", name: "Family", personIds: ["a", "b"])
    private let uni = SavedGroup(id: "g2", name: "Uni friends", personIds: ["c"])

    func testSamePeopleAsAnotherListIsRefused() {
        XCTAssertEqual(YourGroupsViewModel.membersError(["a", "b"], existing: [family, uni]),
                       "Your list Family already has exactly these people.")
        // Order doesn't matter: it's the same people.
        XCTAssertNotNil(YourGroupsViewModel.membersError(["b", "a"], existing: [family]))
    }

    func testSharingSomePeopleIsFine() {
        XCTAssertNil(YourGroupsViewModel.membersError(["a"], existing: [family]))
        XCTAssertNil(YourGroupsViewModel.membersError(["a", "b", "c"], existing: [family, uni]))
    }

    func testEditingAListCanKeepItsOwnPeople() {
        XCTAssertNil(YourGroupsViewModel.membersError(["a", "b"], existing: [family], editing: "g1"))
        XCTAssertNotNil(YourGroupsViewModel.membersError(["a", "b"], existing: [family, uni], editing: "g2"))
    }

    func testYourOwnIdDoesNotCount() {
        // You are never saved in your own list, so "me + a + b" is the same as "a + b".
        XCTAssertNotNil(YourGroupsViewModel.membersError(["me", "a", "b"], existing: [family], myId: "me"))
    }

    func testNoPeopleShowsNoMessage() {
        XCTAssertNil(YourGroupsViewModel.membersError([], existing: [family]))
    }
}

final class YourListsNameTests: XCTestCase {
    func testOnlyNumbersOrSymbolsIsRefused() {
        XCTAssertEqual(YourGroupsViewModel.nameError("@@@4389035840958", existing: []),
                       "Use at least one letter in the name.")
        XCTAssertNotNil(YourGroupsViewModel.nameError("12345", existing: []))
        XCTAssertNotNil(YourGroupsViewModel.nameError("!!!", existing: []))
    }

    func testLettersWithNumbersOrEmojiAreFine() {
        XCTAssertNil(YourGroupsViewModel.nameError("Class 2026", existing: []))
        XCTAssertNil(YourGroupsViewModel.nameError("Family 🏡", existing: []))
        XCTAssertNil(YourGroupsViewModel.nameError("العائلة", existing: []))
    }
}

final class GroupPicksTests: XCTestCase {
    func testOnlyTheTappedGroupIsMarked() {
        var picks = GroupPicks()
        picks.pick("dinner", members: ["a", "b", "c"])
        let selected: Set<String> = ["a", "b", "c"]
        XCTAssertTrue(picks.isPicked("dinner", members: ["a", "b", "c"], selected: selected))
        XCTAssertFalse(picks.isPicked("mine", members: ["a", "b"], selected: selected))
    }

    func testUntappingKeepsPeopleOfAnotherTappedGroup() {
        var picks = GroupPicks()
        picks.pick("mine", members: ["a", "b"])
        picks.pick("dinner", members: ["a", "b", "c"])
        XCTAssertEqual(picks.unpick("dinner", members: ["a", "b", "c"], selected: ["a", "b", "c"]), ["c"])
    }
}
