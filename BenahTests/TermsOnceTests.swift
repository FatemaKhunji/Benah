// The rules of each module are asked once per account, whatever happens to the saved profile.

import XCTest
@testable import Benah

private final class SignedIn: AuthService, @unchecked Sendable {
    let currentUserId: String?
    let currentPhoneNumber: String? = nil
    init(_ id: String) { currentUserId = id }
    func sendCode(toLocalNumber number: String) async throws -> String { "" }
    func verify(code: String, verificationId: String) async throws -> String { "" }
    func signIn(phone: String, password: String) async throws -> String { "" }
    func signIn(email: String, password: String) async throws -> String { "" }
    func requestLoginEmail(_ email: String) async throws {}
    func verifiedLoginEmail() async -> String? { nil }
    func setPassword(_ password: String) async throws {}
    func sendPasswordReset(toEmail email: String) async throws {}
    func signOut() throws {}
    func deleteCurrentUser() async throws {}
}

@MainActor
final class TermsOnceTests: XCTestCase {
    private let store = MemoryStore()
    private let suite = "terms-once-tests"
    private lazy var defaults = UserDefaults(suiteName: suite)!

    override func setUp() async throws {
        defaults.removePersistentDomain(forName: suite)
        for id in ["sara", "huda"] {
            store.docs[FirestorePath.user(id)] = AppUser(id: id, firstName: id, surname: "Test", phone: "39000000", monthlyLimit: Money(dinars: 50))
        }
    }

    private func saved(_ id: String = "sara") -> AppUser { store.docs[FirestorePath.user(id)] as! AppUser }

    /// The app opened by this person, on this phone or on another one.
    private func open(_ id: String = "sara", otherPhone: Bool = false) async -> AppSession {
        let other = UserDefaults(suiteName: suite + "-other")!
        other.removePersistentDomain(forName: suite + "-other")
        let session = AppSession(store: store, auth: SignedIn(id), agreements: AgreementMemory(defaults: otherPhone ? other : defaults))
        await session.restore()
        await session.restoringAgreements?.value
        return session
    }

    func testAgreeingCountsAtOnceAndForOneModule() async {
        let session = await open()
        XCTAssertFalse(session.hasAcceptedTerms(for: .qattah))
        await session.recordTermsAccepted(for: .qattah)
        XCTAssertTrue(session.hasAcceptedTerms(for: .qattah))
        XCTAssertFalse(session.hasAcceptedTerms(for: .lammah))
        XCTAssertFalse(session.hasAcceptedTerms(for: .jamiya))
        XCTAssertNotNil(saved().qattahTermsAcceptedAt)
        XCTAssertNil(saved().lammahTermsAcceptedAt)
    }

    func testAFailedSaveIsSavedTheNextTime() async {
        let session = await open()
        store.refusesUpdating = true
        await session.recordTermsAccepted(for: .lammah)
        XCTAssertTrue(session.hasAcceptedTerms(for: .lammah))
        XCTAssertNil(saved().lammahTermsAcceptedAt)

        store.refusesUpdating = false
        let again = await open()
        XCTAssertTrue(again.hasAcceptedTerms(for: .lammah))
        XCTAssertNotNil(saved().lammahTermsAcceptedAt)
    }

    /// An older version of the app saves the profile without the dates it doesn't know.
    func testAnErasedAgreementComesBack() async {
        await open().recordTermsAccepted(for: .qattah)
        let date = saved().qattahTermsAcceptedAt
        var erased = saved()
        erased.qattahTermsAcceptedAt = nil
        erased.firstName = "New name"
        store.docs[FirestorePath.user("sara")] = erased

        let session = await open()
        XCTAssertTrue(session.hasAcceptedTerms(for: .qattah))
        XCTAssertEqual(saved().qattahTermsAcceptedAt, date)
        XCTAssertEqual(saved().firstName, "New name", "only the date is saved")

        store.docs[FirestorePath.user("sara")] = erased
        await session.refreshProfile()
        XCTAssertTrue(session.hasAcceptedTerms(for: .qattah))
    }

    func testAnOldCopyDoesNotEraseAnAgreement() async throws {
        let second = await open(otherPhone: true)
        await open().recordTermsAccepted(for: .lammah)
        var old = try XCTUnwrap(second.currentUser)
        XCTAssertNil(old.lammahTermsAcceptedAt)
        old.monthlyLimit = nil
        try await second.saveProfile(old)
        XCTAssertNotNil(saved().lammahTermsAcceptedAt)
        XCTAssertNil(saved().monthlyLimit, "clearing something else still works")
        XCTAssertTrue(second.hasAcceptedTerms(for: .lammah))
    }

    func testANewProfileIsCreated() async throws {
        let session = await open("noor")
        XCTAssertNil(session.currentUser)
        try await session.saveProfile(AppUser(id: "noor", firstName: "Noor", surname: "Test", phone: "39000001"))
        XCTAssertEqual(saved("noor").firstName, "Noor")
        XCTAssertFalse(session.hasAcceptedTerms(for: .jamiya))
    }

    func testAFailedProfileSaveIsStillAnError() async throws {
        let session = await open()
        store.refusesUpdating = true
        var edited = try XCTUnwrap(session.currentUser)
        edited.firstName = "Other"
        do { try await session.saveProfile(edited); XCTFail("went through") } catch {}
        XCTAssertEqual(session.currentUser?.firstName, "sara")
    }

    func testAnotherAccountOnThisPhoneIsAskedItself() async {
        await open().recordTermsAccepted(for: .jamiya)
        let session = await open("huda")
        XCTAssertFalse(session.hasAcceptedTerms(for: .jamiya))
        XCTAssertNil(saved("huda").termsAcceptedAt)
    }
}
