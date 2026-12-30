// ContactSuggestionsTests.swift
// Contacts that show while a name or number is typed in Qattah → Add people.

import XCTest
@testable import Benah

final class ContactSuggestionsTests: XCTestCase {
    private let contacts = [
        PhoneContact(id: "1", name: "Ali Hasan", phone: "33112233", contactId: "a"),
        PhoneContact(id: "2", name: "Mariam Ali", phone: "39991122", contactId: "b"),
        PhoneContact(id: "3", name: "Sara Ali", phone: "39123456", contactId: "c"),
        PhoneContact(id: "4", name: "Sara Ali", phone: "66123456", contactId: "c"),
        PhoneContact(id: "5", name: "Zoë", phone: "36000000", contactId: "d"),
        PhoneContact(id: "6", name: "سارة أحمد", phone: "34000000", contactId: "e"),
    ]

    private func ids(_ typed: String) -> [String] { ContactSuggestions.matching(typed, in: contacts).map(\.id) }

    func testByName() {
        XCTAssertEqual(ids("ali"), ["1", "2", "3", "4"], "first names first")
        XCTAssertEqual(ids("Sa"), ["3", "4"], "both numbers of one contact")
        XCTAssertEqual(ids("sa al"), ["3", "4"])
        XCTAssertEqual(ids("ZOE"), ["5"])
        XCTAssertEqual(ids("سار"), ["6"])
        XCTAssertEqual(ids("ara"), [], "words start with it")
        XCTAssertEqual(ids("  "), [])
        XCTAssertEqual(ids(""), [])
    }

    func testByNumber() {
        XCTAssertEqual(ids("3"), [], "nearly everyone")
        XCTAssertEqual(ids("39"), ["2", "3"])
        XCTAssertEqual(ids("1234"), ["3", "4"])
        XCTAssertEqual(ids("973391"), ["3"], "with Bahrain's code")
        XCTAssertEqual(ids("39123456"), [], "complete: nothing left to suggest")
    }

    func testTheFieldKeepsNamesAndCleansNumbers() {
        XCTAssertEqual(NumberEntry.clean("Sara Ali"), "Sara Ali")
        XCTAssertEqual(NumberEntry.clean("+973 3912 3456"), "97339123456")
        XCTAssertEqual(NumberEntry.clean("3912-34"), "391234")
        XCTAssertEqual(NumberEntry.localDigits("0097339123456"), "39123456")
        XCTAssertEqual(NumberEntry.localDigits("Ali 2"), "")
        XCTAssertTrue(NumberEntry.isFullNumber("39123456"))
        XCTAssertTrue(NumberEntry.isFullNumber("97339123456"))
        XCTAssertFalse(NumberEntry.isFullNumber("9733912345"), "one digit short, although it has more than 8")
    }
}
