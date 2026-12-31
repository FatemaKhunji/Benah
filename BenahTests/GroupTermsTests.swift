// The rules shown the first time someone creates or joins a Jam'iya, a Lammah or a Qattah.

import XCTest
@testable import Benah

final class GroupTermsTests: XCTestCase {
    private var person: AppUser { AppUser(id: "a", firstName: "Sara", surname: "Ali", phone: "39123456") }

    func testEachModuleIsAgreedToOnItsOwn() {
        var user = person
        XCTAssertTrue(Module.allCases.allSatisfy { !user.hasAcceptedTerms(for: $0) })
        user.acceptTerms(for: .qattah)
        XCTAssertTrue(user.hasAcceptedTerms(for: .qattah))
        XCTAssertFalse(user.hasAcceptedTerms(for: .lammah))
        XCTAssertFalse(user.hasAcceptedTerms(for: .jamiya))
        user.acceptTerms(for: .lammah)
        XCTAssertTrue(user.hasAcceptedTerms(for: .lammah))
    }

    /// Someone who agreed to the Jam'iya rules before the others existed.
    func testAnOlderProfileStillLoadsAndKeepsItsAgreement() throws {
        var old = person
        old.acceptTerms(for: .jamiya)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json["lammahTermsAcceptedAt"] = nil
        json["qattahTermsAcceptedAt"] = nil
        let user = try JSONDecoder().decode(AppUser.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(user.hasAcceptedTerms(for: .jamiya))
        XCTAssertFalse(user.hasAcceptedTerms(for: .lammah))
        XCTAssertFalse(user.hasAcceptedTerms(for: .qattah))
    }

    func testEveryModuleHasItsWords() {
        for module in Module.allCases {
            let terms = GroupTerms.of(module)
            XCTAssertFalse(terms.create.isEmpty || terms.join.isEmpty || terms.sections.isEmpty, module.rawValue)
            XCTAssertTrue((3...4).contains(terms.mustKnow.count), "\(module.rawValue): the last card must fit")
            XCTAssertTrue(terms.rules.allSatisfy { !$0.rules.isEmpty }, module.rawValue)
            // The lists use these as ids.
            XCTAssertEqual(Set(terms.rules.map(\.title)).count, terms.rules.count, module.rawValue)
            XCTAssertEqual(Set(terms.mustKnow).count, terms.mustKnow.count, module.rawValue)
        }
    }
}
