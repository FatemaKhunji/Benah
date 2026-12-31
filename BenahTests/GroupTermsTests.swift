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

    /// The rules are for people new to a module: agreeing or having used it is enough.
    func testRulesAreOnlyForSomeoneNewToTheModule() {
        var user = person
        XCTAssertTrue(Module.allCases.allSatisfy { user.needsTerms(for: $0) })
        user.acceptTerms(for: .qattah)
        user.markUsed([.lammah])
        XCTAssertFalse(user.needsTerms(for: .qattah))
        XCTAssertFalse(user.needsTerms(for: .lammah))
        XCTAssertFalse(user.hasAcceptedTerms(for: .lammah), "used isn't recorded as agreed")
        XCTAssertTrue(user.needsTerms(for: .jamiya))
    }

    /// Saving an older copy of the profile (another phone) doesn't bring the rules back.
    func testUsedModulesSurviveAnOlderCopy() {
        var newest = person
        newest.markUsed([.qattah])
        XCTAssertFalse(person.keepingAgreements(of: newest).needsTerms(for: .qattah))
        XCTAssertNil(person.keepingAgreements(of: person).usedModules)
    }

    func testOnlyGroupsTheyReallyJoinedCountAsUsed() async {
        let store = MemoryStore()
        var jamiya = Jamiya(id: "j", name: "Family", hostId: "b", memberIds: ["b", "a"], memberCount: 3,
                            monthlyContribution: Money(fils: 10_000), joinCode: "FAM482")
        jamiya.invitedIds = ["a"]
        store.docs["jamiyas/j"] = jamiya
        let invited = await ModuleUse.used(by: "a", among: Set(Module.allCases), store: store)
        XCTAssertEqual(invited, [], "an unanswered invitation doesn't count")

        jamiya.invitedIds = []
        store.docs["jamiyas/j"] = jamiya
        let joined = await ModuleUse.used(by: "a", among: Set(Module.allCases), store: store)
        XCTAssertEqual(joined, [.jamiya])
    }

    /// Profile → Terms of use and Create account show every rule of every module.
    @MainActor
    func testTheGeneralTermsHaveAllTheModuleRules() throws {
        for module in Module.allCases {
            let part = try XCTUnwrap(TermsView.parts.first { $0.title == module.displayName }, module.rawValue)
            let shown = Set(part.sections.flatMap(\.paragraphs))
            XCTAssertTrue(GroupTerms.of(module).rules.flatMap(\.rules).allSatisfy(shown.contains), module.rawValue)
            XCTAssertEqual(Set(part.sections.map(\.id)).count, part.sections.count, "\(module.rawValue): titles are ids")
        }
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
