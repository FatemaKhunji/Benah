// DeleteAccountJamiyaTests.swift
// Deleting an account takes the person out of every Jam'iya that hasn't started.
// The store is a dictionary: nothing leaves the test, and no account is deleted.

import XCTest
@testable import Benah

@MainActor
final class DeleteAccountJamiyaTests: XCTestCase {
    private let store = MemoryStore()
    private let path = FirestorePath.jamiyas + "/j"
    private let sara = AppUser(id: "sara", firstName: "Sara", surname: "Hasan", phone: "39000000")

    /// Full and due today: Ali hosts, Sara has round 2, Huda round 3.
    override func setUp() async throws {
        var jamiya = Jamiya(id: "j", name: "Family", hostId: "ali", memberIds: ["ali", "sara", "huda"], memberCount: 3,
                            monthlyContribution: Money(dinars: 50), status: .waiting, joinCode: "J-ABCDE",
                            startDate: BenahTime.today, turns: ["ali": 1, "sara": 2, "huda": 3])
        jamiya.acceptRules(as: "sara")
        jamiya.acceptRules(as: "huda")
        store.docs[path] = jamiya
    }
    private var saved: Jamiya { store.docs[path] as! Jamiya }
    private func edit(_ change: (inout Jamiya) -> Void) { var j = saved; change(&j); store.docs[path] = j }
    private func leave() async throws { try await DeleteAccountService.leaveWaitingJamiyas(me: sara, store: store) }

    func testThePlaceAndTurnAreFreeAndItCantStart() async throws {
        XCTAssertTrue(saved.isDueToStart)
        try await leave()
        XCTAssertEqual(saved.memberIds, ["ali", "huda"])
        XCTAssertEqual(saved.turns, ["ali": 1, "huda": 3])
        XCTAssertFalse(saved.isDueToStart)
        XCTAssertEqual(saved.freeTurns, [2])
        let told = store.docs.filter { $0.key.hasPrefix(FirestorePath.notifications(of: "ali")) }
            .compactMap { $0.value as? AppNotification }
        XCTAssertEqual(told.map(\.title), ["Sara Hasan left Family"])
    }

    func testTheHostCanAddSomeoneAndPickANewDate() async throws {
        try await leave()
        let ali = JamiyaService(store: store, me: AppUser(id: "ali", firstName: "Ali", surname: "X", phone: "39000001"))
        try await ali.invite(["noor"], to: "j")
        XCTAssertEqual(saved.memberIds, ["ali", "huda", "noor"])
        // The day after the start day.
        edit { $0.startDate = BenahTime.calendar.date(byAdding: .day, value: -1, to: BenahTime.today) }
        let newDate = BenahTime.calendar.date(byAdding: .day, value: 7, to: BenahTime.today)!
        try await ali.updateDetails("j", name: "Family", description: "", memberCount: 3,
                                    monthly: Money(dinars: 50), startDate: newDate)
        XCTAssertEqual(saved.startDate, newDate)
    }

    func testEachReasonOpensItsGroup() {
        let host = DeleteAccountService.jamiyaReasons([saved], uid: "ali")
        XCTAssertEqual(host.map(\.module), [.jamiya])
        XCTAssertEqual(host.map(\.groupId), ["j"])
        XCTAssertTrue(DeleteAccountService.jamiyaReasons([saved], uid: "sara").isEmpty) // hasn't started: she just leaves it
        edit { $0.status = .active }
        XCTAssertEqual(DeleteAccountService.jamiyaReasons([saved], uid: "sara").map(\.groupId), ["j"])
    }

    func testAnInvitationIsDeclined() async throws {
        edit { $0.invitedIds = ["sara"]; $0.turns["sara"] = nil }
        try await leave()
        XCTAssertEqual(saved.memberIds, ["ali", "huda"])
        XCTAssertEqual(saved.invited, [])
    }

    func testAnOpenSwapRequestCloses() async throws {
        let request = try await JamiyaService(store: store, me: sara).requestTurnSwap(3, in: "j")
        try await leave()
        let after = store.docs[FirestorePath.swapRequests(of: "j") + "/\(request.id)"] as? SwapRequest
        XCTAssertEqual(after?.status, .cancelled)
        XCTAssertFalse(saved.memberIds.contains("sara"))
    }

    func testARunningOneStillStopsIt() async throws {
        edit { $0.status = .active }
        do { try await leave(); XCTFail("went through") } catch { XCTAssertTrue(error is DeleteAccountError) }
        XCTAssertTrue(saved.memberIds.contains("sara"))
    }

    func testTheHostStillStopsIt() async throws {
        edit { $0.hostId = "sara" }
        do { try await leave(); XCTFail("went through") } catch { XCTAssertTrue(error is DeleteAccountError) }
        XCTAssertTrue(saved.memberIds.contains("sara"))
    }

    func testStartingAtThatMomentStopsIt() async throws {
        store.beforeUpdate = { [self] in edit { $0.status = .active } }
        do { try await leave(); XCTFail("went through") } catch { XCTAssertTrue(error is DeleteAccountError) }
        XCTAssertEqual(saved.turns["sara"], 2)
    }

    func testAFailedLeaveStopsIt() async throws {
        store.beforeUpdate = { [self] in store.docs[path] = nil }
        do { try await leave(); XCTFail("went through") } catch { XCTAssertEqual(error as? JamiyaError, .notFound) }
    }
}
