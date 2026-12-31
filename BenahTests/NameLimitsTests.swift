// NameLimitsTests.swift
// The limits for people's names (20) and group names (30), and names from before the limits.

import XCTest
@testable import Benah

final class NameLimitsTests: XCTestCase {

    private let twenty = String(repeating: "a", count: 20)
    private let thirty = String(repeating: "a", count: 30)

    // MARK: - People

    func testTwentyLettersAreAllowed() {
        XCTAssertFalse(PersonName.isTooLong(twenty))
        XCTAssertTrue(PersonName.isTooLong(twenty + "a"))
    }

    func testSpacesAroundTheNameDontCount() {
        XCTAssertFalse(PersonName.isTooLong("  \(twenty)  "))
    }

    func testAnOlderLongNameCanStay() {
        let old = twenty + "bcd"
        XCTAssertFalse(PersonName.isTooLong(old, original: old))
        XCTAssertTrue(PersonName.isTooLong(old + "e", original: old))
        XCTAssertEqual(PersonName.typingLimit(original: old), old.count)
        XCTAssertEqual(PersonName.typingLimit(original: "Sara"), PersonName.limit)
    }

    @MainActor
    func testSignUpStopsALongName() {
        let model = NameViewModel(userId: "me", phone: "39000000", session: AppSession.make())
        model.firstName = twenty + "a"
        model.surname = "Ahmed"
        XCTAssertFalse(model.continueFromName())
        XCTAssertNotNil(model.nameError)
        model.firstName = twenty
        XCTAssertTrue(model.continueFromName())
        XCTAssertEqual(model.step, .password)
    }

    // MARK: - Groups

    @MainActor
    func testTheThreeModulesShareOneLimit() {
        XCTAssertEqual(JamiyaRules.nameLimit, 30)
        XCTAssertEqual(LammahRules.nameLimit, JamiyaRules.nameLimit)
        XCTAssertEqual(QattahSetupViewModel.longestTitle, JamiyaRules.nameLimit)
        XCTAssertEqual(YourGroupsViewModel.maxNameLength, JamiyaRules.nameLimit)
    }

    @MainActor
    func testQattahNameLimit() {
        let most = QattahSetupViewModel.longestTitle
        XCTAssertNil(QattahSetupViewModel.nameProblem(thirty, what: "it", most: most))
        XCTAssertNotNil(QattahSetupViewModel.nameProblem(thirty + "a", what: "it", most: most))
    }
}
