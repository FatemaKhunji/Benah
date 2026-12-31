// JamiyaTurnsAndInvitesTests.swift
// Asking for a taken month without having a turn, and who can add people.
// The store is a dictionary: nothing leaves the test.

import XCTest
@testable import Benah

final class MemoryStore: DataStore, @unchecked Sendable {
    var docs: [String: Any] = [:]
    var refusesCreating = false
    var refusesUpdating = false
    /// Runs just before the next update: someone else was faster.
    var beforeUpdate: (() -> Void)?
    struct Offline: Error {}

    private func all<T>(_ collection: String) -> [T] {
        docs.filter { $0.key.hasPrefix(collection + "/") && !$0.key.dropFirst(collection.count + 1).contains("/") }
            .compactMap { $0.value as? T }
    }
    func get<T: Codable & Sendable>(_ type: T.Type, at path: String) async throws -> T? { docs[path] as? T }
    func set<T: Codable & Sendable>(_ value: T, at path: String) async throws { docs[path] = value }
    func delete(at path: String) async throws { docs[path] = nil }
    func list<T: Codable & Sendable>(_ type: T.Type, in collection: String, whereArray field: String?, contains value: String?) async throws -> [T] { all(collection) }
    func list<T: Codable & Sendable>(_ type: T.Type, in collection: String, whereField field: String, equals value: String) async throws -> [T] { all(collection) }
    func listen<T: Codable & Sendable>(_ type: T.Type, in collection: String, whereArray field: String?, contains value: String?) -> AsyncThrowingStream<[T], Error> { AsyncThrowingStream { $0.finish() } }
    func listen<T: Codable & Sendable>(_ type: T.Type, at path: String) -> AsyncThrowingStream<T?, Error> { AsyncThrowingStream { $0.finish() } }
    func count(in collection: String, whereField field: String?, equals value: String?) async throws -> Int { 0 }
    func count(in collection: String, dateField: String, from: Date, to: Date) async throws -> Int { 0 }
    func create<T: Codable & Sendable>(_ value: T, at path: String) async throws {
        if refusesCreating { throw Offline() }
        docs[path] = value
    }
    func update<T: Codable & Sendable>(_ type: T.Type, at path: String, _ change: @escaping @Sendable (inout T) throws -> Void) async throws -> T {
        if refusesUpdating { throw Offline() }
        beforeUpdate?()
        beforeUpdate = nil
        guard var value = docs[path] as? T else { throw DataStoreError.notFound }
        try change(&value)
        docs[path] = value
        return value
    }
    func update<T: Codable & Sendable>(_ type: T.Type, at path: String, alsoCreating extra: BatchWrite, _ change: @escaping @Sendable (inout T) throws -> Void) async throws -> T {
        try await update(type, at: path, change)
    }
    func updateTogether<A: Codable & Sendable, B: Codable & Sendable>(
        _ first: A.Type, at firstPath: String, _ second: B.Type, at secondPath: String,
        _ change: @escaping @Sendable (inout A, inout B) throws -> Void) async throws -> A {
        guard var a = docs[firstPath] as? A, var b = docs[secondPath] as? B else { throw DataStoreError.notFound }
        try change(&a, &b)
        docs[firstPath] = a
        docs[secondPath] = b
        return a
    }
    func writeTogether(_ writes: [BatchWrite]) async throws {}
}

@MainActor
final class JamiyaTurnsAndInvitesTests: XCTestCase {
    private let store = MemoryStore()
    private let path = FirestorePath.jamiyas + "/j"

    /// Ali hosts, Sara has round 2, Huda no turn yet, Noor is invited. Five places.
    override func setUp() async throws {
        store.docs[path] = Jamiya(id: "j", name: "Family", hostId: "ali", memberIds: ["ali", "sara", "huda", "noor"], memberCount: 5,
                                  monthlyContribution: Money(dinars: 50), status: .waiting, joinCode: "J-ABCDE", startDate: .now.addingTimeInterval(9 * 86_400),
                                  turns: ["ali": 1, "sara": 2], invitedIds: ["noor"])
    }
    private var saved: Jamiya { store.docs[path] as! Jamiya }
    private var requests: [SwapRequest] { store.docs.values.compactMap { $0 as? SwapRequest } }
    private func service(_ id: String) -> JamiyaService {
        JamiyaService(store: store, me: AppUser(id: id, firstName: id, surname: "X", phone: "39000000"))
    }
    private func edit(_ change: (inout Jamiya) -> Void) { var j = saved; change(&j); store.docs[path] = j }

    // MARK: - Asking for a month without a turn

    private func ask() async throws -> SwapRequest { try await service("huda").askForTurn(2, of: "sara", in: "j", message: "Please") }
    private func expect(_ expected: JamiyaError, line: UInt = #line, _ work: () async throws -> Void) async {
        do { try await work(); XCTFail("went through", line: line) } catch { XCTAssertEqual(error as? JamiyaError, expected, line: line) }
    }

    func testAskingChangesNothingYet() async throws {
        let request = try await ask()
        XCTAssertTrue(request.asksForTurn)
        XCTAssertNil(request.fromRound)
        XCTAssertEqual(request.toRound, 2)
        XCTAssertEqual(saved.turns, ["ali": 1, "sara": 2])
        XCTAssertTrue([request].needsMe("sara", in: saved))
        XCTAssertFalse([request].needsMe("huda", in: saved))
        XCTAssertTrue(saved.canHaveSwaps("sara"))
        await expect(.pendingRequest) { _ = try await self.service("huda").askForTurn(1, of: "ali", in: "j") }
    }

    func testAgreeingGivesBothTheirMonthTogether() async throws {
        let request = try await ask()
        _ = try await service("sara").giveTurn(for: request, taking: 4, in: "j")
        XCTAssertEqual(saved.turns, ["ali": 1, "sara": 4, "huda": 2])
        XCTAssertEqual(saved.turnRequest, request.id)
        XCTAssertEqual(requests.map(\.status), [.accepted])
        XCTAssertEqual(requests.first?.acceptedBy, "sara")
        await expect(.requestClosed) { _ = try await self.service("sara").giveTurn(for: request, taking: 5, in: "j") }
    }

    func testAPickedMonthThatWasJustTakenChangesNothing() async throws {
        let request = try await ask()
        await expect(.turnTaken) { _ = try await self.service("sara").giveTurn(for: request, taking: 1, in: "j") }
        await expect(.turnTaken) { _ = try await self.service("sara").giveTurn(for: request, taking: 9, in: "j") }
        XCTAssertEqual(saved.turns, ["ali": 1, "sara": 2])
        XCTAssertEqual(requests.map(\.status), [.pending])
    }

    func testARequestEndsWhenThingsChange() async throws {
        let request = try await ask()
        let changes: [(inout Jamiya) -> Void] = [
            { $0.turns["huda"] = 3 }, { $0.turns["sara"] = 3 }, { $0.status = .active },
            { $0.memberIds.removeAll { $0 == "huda" } }, { $0.turns["sara"] = nil; $0.memberIds.removeAll { $0 == "sara" } },
        ]
        for (place, change) in changes.enumerated() {
            var j = saved
            change(&j)
            XCTAssertFalse(request.isStillValid(in: j), "number \(place)")
        }
        edit { $0.turns["huda"] = 3 }
        await expect(.swapNotPossible) { _ = try await self.service("sara").giveTurn(for: request, taking: 4, in: "j") }
        XCTAssertEqual(saved.turns, ["ali": 1, "sara": 2, "huda": 3])
        XCTAssertEqual(requests.map(\.status), [.cancelled])
        XCTAssertEqual(requests.first?.invalidated, true)
    }

    func testWhoCanAskAndAgree() async throws {
        await expect(.swapNotPossible) { _ = try await self.service("noor").askForTurn(2, of: "sara", in: "j") } // only invited
        await expect(.swapNotPossible) { _ = try await self.service("ali").askForTurn(2, of: "sara", in: "j") } // has a turn
        await expect(.swapNotPossible) { _ = try await self.service("huda").askForTurn(3, of: "sara", in: "j") } // not Sara's
        let request = try await ask()
        await expect(.swapNotPossible) { _ = try await self.service("ali").giveTurn(for: request, taking: 4, in: "j") }
        await expect(.swapNotPossible) { try await self.service("sara").respond(to: request, accept: true, in: "j") }
        XCTAssertEqual(saved.turns, ["ali": 1, "sara": 2])
    }

    // MARK: - Adding people

    func testAMemberWhoJoinedAddsPeopleAsInvited() async throws {
        try await service("sara").invite(["mona"], to: "j")
        XCTAssertEqual(saved.memberIds, ["ali", "sara", "huda", "noor", "mona"])
        XCTAssertEqual(saved.invited, ["noor", "mona"])
        XCTAssertEqual(saved.hostId, "ali")
    }

    func testAddingIsRefused() async throws {
        func refused(_ who: String, _ people: [String], _ expected: JamiyaError, line: UInt = #line) async {
            do { try await service(who).invite(people, to: "j"); XCTFail("added", line: line) } catch { XCTAssertEqual(error as? JamiyaError, expected, line: line) }
        }
        await refused("noor", ["mona"], .joinFirst)
        await refused("stranger", ["mona"], .joinFirst)
        await refused("sara", ["mona", "dana"], .full)
        edit { $0.status = .active }
        await refused("sara", ["mona"], .alreadyStarted)
        XCTAssertEqual(saved.memberIds.count, 4)
    }

    func testARestrictedMemberCannotAdd() async throws {
        var me = AppUser(id: "sara", firstName: "Sara", surname: "X", phone: "39000000")
        me.status = .limited
        do {
            try await JamiyaService(store: store, me: me).invite(["mona"], to: "j")
            XCTFail("added")
        } catch { XCTAssertTrue(error is AccountLimitError) }
        XCTAssertEqual(saved.memberIds.count, 4)
    }
}

/// Under review: the host can't delete the group until the review ends (31 Dec).
@MainActor final class ReviewBlocksDeleteTests: XCTestCase {
    private let store = MemoryStore()
    private func person(_ id: String) -> AppUser { AppUser(id: id, firstName: id, surname: "X", phone: "39000000") }
    private var admin: AdminService {
        var me = person("admin")
        me.role = .admin
        return AdminService(store: store, notifications: NotificationService(store: store), admin: me)
    }
    private func lammah() -> Lammah {
        let l = Lammah(id: "l", title: "Beach day", hostId: "h", participantIds: ["h", "a"], approach: .dateFirst, joinCode: "L-TEST1")
        store.docs["lammahs/l"] = l
        return l
    }
    private func report() -> Report {
        let r = Report(id: "r", reporterId: "a", reporterName: "Ali", module: .lammah, groupId: "l", reason: ReportReason.fakeGroup)
        store.docs["reports/r"] = r
        return r
    }
    private func hostDeletes() async throws { try await LammahService(store: store, me: person("h")).delete("l") }
    private func assertBlocked(_ why: String, line: UInt = #line) async {
        do { try await hostDeletes(); XCTFail(why, line: line) } catch { XCTAssertEqual(error.localizedDescription, GroupHold.message, line: line) }
        XCTAssertNotNil(store.docs["lammahs/l"], line: line)
    }

    func testAReviewWithoutAReportBlocksTheHostUntilItEnds() async throws {
        let group = AdminGroup(source: .lammah(lammah()))
        try await admin.startReview(of: group)
        XCTAssertNotNil(store.docs["groupHolds/l"], "the rules check this one")
        await assertBlocked("under review")
        try await admin.endReview(of: group)
        XCTAssertNil(store.docs["groupHolds/l"])
        try await hostDeletes()
        XCTAssertNil(store.docs["lammahs/l"])
    }

    func testAReviewFromBeforeStillBlocks() async throws {
        _ = lammah()
        store.docs["groupReviews/l"] = GroupReview(id: "l", module: .lammah, groupName: "Beach day", adminId: "admin")
        await assertBlocked("an older review has no hold")
    }

    func testClosingTheReportKeepsTheReviewsHold() async throws {
        let group = AdminGroup(source: .lammah(lammah()))
        try await admin.startReview(of: group)
        _ = report()
        store.docs["reports/r"] = nil   // closed
        await admin.releaseHold("r", groupId: "l")
        await assertBlocked("still under review")
    }

    func testEndingTheReviewKeepsTheReportsHold() async throws {
        let group = AdminGroup(source: .lammah(lammah()))
        try await admin.startReview(of: group)
        _ = try await admin.take(report())
        try await admin.endReview(of: group)
        XCTAssertEqual((store.docs["groupHolds/l"] as? GroupHold)?.reportId, "r")
        await assertBlocked("still reported")
    }

    func testAnAdminsDeleteLeavesNothingBehind() async throws {
        let group = AdminGroup(source: .lammah(lammah()))
        try await admin.startReview(of: group)
        store.docs["admins/admin"] = StaffRecord(id: "admin", superAdmin: true)
        try await admin.delete(group, note: "Fake")
        XCTAssertNil(store.docs["lammahs/l"])
        XCTAssertNil(store.docs["groupReviews/l"])
        XCTAssertNil(store.docs["groupHolds/l"])
    }

    func testOnlyTheSuperAdminDeletesAndWritesWhy() async throws {
        let group = AdminGroup(source: .lammah(lammah()))
        for staff in [StaffRecord(id: "admin"), StaffRecord(id: "admin", superAdmin: false)] {
            store.docs["admins/admin"] = staff
            do { try await admin.delete(group, note: "Fake"); XCTFail("not the super admin") } catch is AdminError {}
        }
        store.docs["admins/admin"] = StaffRecord(id: "admin", superAdmin: true)
        do { try await admin.delete(group, note: "  \n "); XCTFail("no reason") } catch is AdminError {}
        XCTAssertNotNil(store.docs["lammahs/l"])
        XCTAssertTrue(store.docs.values.compactMap { $0 as? AppNotification }.isEmpty, "nobody is told until it's deleted")

        try await admin.delete(group, note: "Offensive name")
        XCTAssertNil(store.docs["lammahs/l"])
        XCTAssertEqual(store.docs.values.compactMap { $0 as? AdminAction }.first?.note, "Offensive name")
        let told = store.docs.values.compactMap { $0 as? AppNotification }
        XCTAssertFalse(told.isEmpty)
        XCTAssertFalse(told.contains { $0.body.contains("Offensive") }, "members don't see the reason")
    }

    func testALammahAnAdminClosedStaysClosed() async throws {
        var l = lammah()
        l.participantIds.append("late")
        l.invitedIds = ["late"]
        l.stage = .confirmed
        l.confirmedDate = BenahTime.today.addingTimeInterval(10 * 86400)
        store.docs["lammahs/l"] = l
        try await admin.close(AdminGroup(source: .lammah(l)), note: "")
        let closed = try XCTUnwrap(store.docs["lammahs/l"] as? Lammah)
        XCTAssertTrue(closed.isCancelled)
        XCTAssertTrue(closed.isOver)
        func blocked(_ why: String, _ action: () async throws -> Void) async {
            do { try await action(); XCTFail(why) } catch is LammahError {} catch { XCTFail("\(why): \(error)") }
        }
        await blocked("accept") { try await LammahService(store: store, me: person("late")).acceptInvitation("l") }
        await blocked("leave") { try await LammahService(store: store, me: person("a")).declineInvitation("l") }
        await blocked("hand over") { try await LammahService(store: store, me: person("h")).leaveAsHost("l", newHostId: "a") }
        await blocked("remove") { try await LammahService(store: store, me: person("h")).removeMember("a", from: "l") }
        await blocked("delete") { try await hostDeletes() }
        XCTAssertEqual(store.docs["lammahs/l"] as? Lammah, closed)
        try await LammahService(store: store, me: person("late")).declineInvitation("l")   // saying no still works
        XCTAssertEqual((store.docs["lammahs/l"] as? Lammah)?.participantIds, ["h", "a"])
    }

    func testALammahClosesWhenOnlyOnePersonIsLeft() async throws {
        store.docs["lammahs/l"] = lammah() // "h" hosts, "a" is in it
        try await LammahService(store: store, me: person("a")).declineInvitation("l")
        let alone = try XCTUnwrap(store.docs["lammahs/l"] as? Lammah)
        XCTAssertTrue(alone.shouldCloseAlone(for: "h"))
        await LammahAutoClose.close("l", me: "h", store: store)
        let closed = try XCTUnwrap(store.docs["lammahs/l"] as? Lammah)
        XCTAssertTrue(closed.isClosedAlone)
        XCTAssertTrue(closed.isOver)
        XCTAssertFalse(closed.shouldCloseAlone(for: "h"), "only once")
    }

    func testTheHostRemindsEachPersonOnceAnHour() async throws {
        let id = UUID().uuidString // the times stay on this device between runs
        store.docs["lammahs/\(id)"] = Lammah(id: id, title: "Beach day", hostId: "h", participantIds: ["h", "a", "b"],
                                             approach: .dateFirst, joinCode: "L-TEST2")
        let service = LammahService(store: store, me: person("h"))
        let one = try await service.remind(["a"], in: id)
        XCTAssertEqual(one.reminded, ["a"])
        let all = try await service.remind(["a", "b"], in: id)
        XCTAssertEqual(all.reminded, ["b"], "a was just reminded")
        let sent = store.docs.values.compactMap { $0 as? AppNotification }
        XCTAssertEqual(sent.count, 2)
        XCTAssertTrue(sent.allSatisfy { LammahReminderTopic($0) == .availability })
        do { _ = try await LammahService(store: store, me: person("a")).remind(["b"], in: id); XCTFail("not the host") } catch is LammahError {}
    }

    func testRemovingTheLastMemberClosesTheLammah() async throws {
        store.docs["lammahs/l"] = lammah()
        try await LammahService(store: store, me: person("h")).removeMember("a", from: "l")
        XCTAssertEqual((store.docs["lammahs/l"] as? Lammah)?.isClosedAlone, true)
    }

    /// Someone who hasn't answered the invitation may still join.
    func testALammahStaysOpenWhileSomeoneIsInvited() async throws {
        var l = lammah()
        l.participantIds.append("late")
        l.invitedIds = ["late"]
        store.docs["lammahs/l"] = l
        try await LammahService(store: store, me: person("a")).declineInvitation("l")
        await LammahAutoClose.close("l", me: "h", store: store)
        XCTAssertEqual((store.docs["lammahs/l"] as? Lammah)?.stage, l.stage)
    }

    func testDeletingALammahShowsABannerToItsMembers() async throws {
        store.docs["lammahs/l"] = lammah()
        try await LammahService(store: store, me: person("h")).delete("l")
        let told = try XCTUnwrap(store.docs.filter { $0.key.hasPrefix("users/a/notifications/") }
            .compactMap { $0.value as? AppNotification }.first)
        XCTAssertEqual(DeviceNotificationContent.make(for: told)?.title, "Lammah cancelled")
        XCTAssertNil(store.docs["lammahs/l"])
    }

    func testClosedAfterItHappenedIsCompletedNotCancelled() {
        var l = lammah()
        l.stage = .completed
        l.confirmedDate = BenahTime.today.addingTimeInterval(-3 * 86400)
        l.closedByAdminAt = .now
        XCTAssertFalse(l.isCancelled)
        XCTAssertTrue(l.isOver)
    }

    func testTheSuperAdminCanDeleteAJamiyaClosedBeforeItStarted() {
        var j = Jamiya(id: "j", name: "Family", hostId: "h", memberIds: ["h", "a"], memberCount: 5,
                       monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1")
        j.status = .completed
        XCTAssertTrue(AdminGroup(source: .jamiya(j)).canDelete)
        j.currentRound = 5   // it ran
        XCTAssertFalse(AdminGroup(source: .jamiya(j)).canDelete)
        j.currentRound = 0
        j.status = .active
        XCTAssertFalse(AdminGroup(source: .jamiya(j)).canDelete)
    }

    func testAClosedJamiyaRefusesOldInvitations() async throws {
        var j = Jamiya(id: "j", name: "Family", hostId: "h", memberIds: ["h", "a"], memberCount: 5,
                       monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1")
        j.invitedIds = ["a"]
        j.status = .completed
        store.docs["jamiyas/j"] = j
        do {
            try await JamiyaService(store: store, me: person("a")).acceptInvitation("j")
            XCTFail("closed")
        } catch { XCTAssertEqual(error as? JamiyaError, .closed) }
        XCTAssertEqual((store.docs["jamiyas/j"] as? Jamiya)?.invited, ["a"])
        XCTAssertTrue(HomeViewModel.split([j], me: "a").invitations.isEmpty)
    }

    func testAWaitingJamiyaIsBlockedToo() async throws {
        let j = Jamiya(id: "j", name: "Family", hostId: "h", memberIds: ["h", "a"], memberCount: 5,
                       monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1")
        store.docs["jamiyas/j"] = j
        let group = AdminGroup(source: .jamiya(j))
        XCTAssertTrue(group.reviewEffect.contains("the host can't delete it"))
        try await admin.startReview(of: group)
        do {
            try await JamiyaService(store: store, me: person("h")).delete("j")
            XCTFail("under review")
        } catch { XCTAssertEqual(error.localizedDescription, GroupHold.message) }
        XCTAssertNotNil(store.docs["jamiyas/j"])
    }
}
