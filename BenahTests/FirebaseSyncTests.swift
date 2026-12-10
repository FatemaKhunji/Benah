// FirebaseSyncTests.swift
// Several real accounts using the app's own JamiyaService against the LOCAL Firebase
// emulators (Auth + Firestore, with firebase/firestore.rules enforced).
//
// Run with the emulators:
//   firebase emulators:exec --only auth,firestore --project demo-benah \
//     "xcodebuild test -project Benah.xcodeproj -scheme Benah -destination 'platform=iOS Simulator,name=iPhone 17'"
// Without the emulators these tests are skipped (never run against real data).

import XCTest
@testable import Benah

@MainActor
final class FirebaseSyncTests: XCTestCase {

    struct Person {
        let user: EmulatorSupport.TestUser
        let profile: AppUser
        var service: JamiyaService { JamiyaService(store: user.store, me: profile) }
        var id: String { user.uid }
    }

    override func setUp() async throws {
        try await super.setUp()
        try await Self.requireEmulators()
    }

    static func requireEmulators() async throws {
        var request = URLRequest(url: URL(string: "http://\(EmulatorSupport.host):\(EmulatorSupport.firestorePort)/")!)
        request.timeoutInterval = 2
        do { _ = try await URLSession.shared.data(for: request) } catch {
            throw XCTSkip("Firebase emulators are not running (see the note at the top of this file).")
        }
    }

    // MARK: - Helpers

    private func person(_ first: String) async throws -> Person {
        let user = try await EmulatorSupport.makeUser(first)
        let profile = AppUser(id: user.uid, firstName: first, surname: "Test", phone: "3\(Int.random(in: 1000000...9999999))")
        try await user.store.set(profile, at: FirestorePath.user(user.uid))
        return Person(user: user, profile: profile)
    }

    /// Host + others, everyone joined (invited and accepted), start date today (Bahrain).
    private func waitingGroup(host: Person, others: [Person], size: Int? = nil,
                              start: Date = BenahTime.today) async throws -> Jamiya {
        let j = try await host.service.create(name: "Sync \(UUID().uuidString.prefix(4))", description: "",
                                              memberCount: size ?? others.count + 1,
                                              monthly: Money(dinars: 50), startDate: start)
        try await host.service.invite(others.map(\.id), to: j.id)
        for other in others { try await other.service.acceptInvitation(j.id) }
        return try await host.service.latest(j.id)
    }

    private func notifications(of p: Person) async throws -> [AppNotification] {
        try await p.user.store.list(AppNotification.self, in: FirestorePath.notifications(of: p.id))
    }

    // MARK: - Create, invite, persistence

    func testCreatedJamiyaPersistsAfterSignOutAndBackIn() async throws {
        let alice = try await person("Alice")
        let j = try await alice.service.create(name: "Persist", description: "d", memberCount: 3,
                                               monthly: Money(dinars: 20), startDate: BenahTime.today)
        let code = try await alice.user.store.get(JoinCode.self, at: FirestorePath.joinCode(JamiyaService.normalised(j.joinCode)))
        XCTAssertEqual(code?.groupId, j.id, "join code lookup saved")

        try alice.user.auth.signOut()
        do {
            _ = try await alice.user.store.list(Jamiya.self, in: FirestorePath.jamiyas, whereArray: "memberIds", contains: alice.id)
            XCTFail("signed-out user must not read Jam'iyas")
        } catch {}

        _ = try await alice.user.auth.signIn(withEmail: alice.user.email, password: "Passw0rd123")
        let mine = try await alice.user.store.list(Jamiya.self, in: FirestorePath.jamiyas, whereArray: "memberIds", contains: alice.id)
        XCTAssertEqual(mine.map(\.id), [j.id])
        XCTAssertEqual(mine.first?.monthlyContribution, Money(dinars: 20))
        XCTAssertEqual(mine.first?.startDate, BenahTime.today, "start date round-trips as an exact Timestamp")
        let profile = try await alice.user.store.get(AppUser.self, at: FirestorePath.user(alice.id))
        XCTAssertEqual(profile?.firstName, "Alice")
    }

    func testInvitationAcceptDeclineAndNotifications() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await alice.service.create(name: "Invites", description: "", memberCount: 3,
                                               monthly: Money(dinars: 10), startDate: BenahTime.today)
        try await alice.service.invite([bob.id, carol.id], to: j.id)
        let checked1 = try await notifications(of: bob)
        XCTAssertTrue(checked1.contains { $0.kind == .invitation && $0.groupId == j.id })

        try await bob.service.acceptInvitation(j.id)
        try await carol.service.declineInvitation(j.id)
        let now = try await alice.service.latest(j.id)
        XCTAssertEqual(Set(now.memberIds), [alice.id, bob.id])
        XCTAssertEqual(now.invited, [])
        let hostNotes = try await notifications(of: alice)
        XCTAssertTrue(hostNotes.contains { $0.kind == .invitationDeclined })
        XCTAssertTrue(hostNotes.contains { $0.title.contains("Bob Test joined") })
        // Server time: within a minute of now, never the phone's clock far off.
        for note in hostNotes { XCTAssertLessThan(abs(note.createdAt.timeIntervalSinceNow), 60) }
    }

    /// Home and the Jam'iya tab, live: an invitation is its own section until it's answered.
    func testInvitationMovesOnHomeWhenAcceptedAndDisappearsWhenDeclined() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await alice.service.create(name: "Home sections", description: "", memberCount: 3,
                                               monthly: Money(dinars: 10), startDate: BenahTime.today)
        // Picked twice (or already a member): one invitation each, never duplicates.
        try await alice.service.invite([bob.id, bob.id, carol.id, alice.id], to: j.id)
        let invited = try await alice.service.latest(j.id)
        XCTAssertEqual(invited.memberIds.sorted(), [alice.id, bob.id, carol.id].sorted())
        XCTAssertEqual(invited.invited.sorted(), [bob.id, carol.id].sorted())

        func homeOf(_ p: Person) async throws -> (invitations: [String], running: [String]) {
            let mine = try await p.user.store.list(Jamiya.self, in: FirestorePath.jamiyas,
                                                   whereArray: "memberIds", contains: p.id)
            let split = HomeViewModel.split(mine, me: p.id)
            return (split.invitations.map(\.id), split.running.map(\.id))
        }
        var bobHome = try await homeOf(bob)
        XCTAssertEqual(bobHome.invitations, [j.id])
        XCTAssertEqual(bobHome.running, [], "not in progress before accepting")
        let aliceHome = try await homeOf(alice)
        XCTAssertEqual(aliceHome.running, [j.id], "the host sees it waiting to start")

        // Bob's live listener moves it once he accepts.
        let stream = bob.user.store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                           whereArray: "memberIds", contains: bob.id)
        try await bob.service.acceptInvitation(j.id)
        var movedLive = false
        for try await items in stream {
            if HomeViewModel.split(items, me: bob.id).running.map(\.id) == [j.id] { movedLive = true; break }
        }
        XCTAssertTrue(movedLive)
        bobHome = try await homeOf(bob)
        XCTAssertEqual(bobHome.invitations, [])

        try await carol.service.declineInvitation(j.id)
        let carolHome = try await homeOf(carol)
        XCTAssertEqual(carolHome.invitations, [], "declined: gone from Home")
        XCTAssertEqual(carolHome.running, [], "and from the Jam'iya tab")
    }

    func testJoinWithCodeFromAnotherAccount() async throws {
        let alice = try await person("Alice"), dave = try await person("Dave")
        let j = try await alice.service.create(name: "Code", description: "", memberCount: 3,
                                               monthly: Money(dinars: 10), startDate: BenahTime.today)
        let found = try await dave.service.find(code: j.joinCode.lowercased())
        XCTAssertEqual(found?.id, j.id, "preview works for a non-member while waiting")
        try await dave.service.joinWithCode(j.id)
        let after = try await alice.service.latest(j.id)
        XCTAssertTrue(after.memberIds.contains(dave.id))
        do { try await dave.service.joinWithCode(j.id); XCTFail("joined twice") } catch JamiyaError.alreadyMember {}
        let checked2 = try await notifications(of: alice)
        XCTAssertTrue(checked2.contains { $0.body.contains("used your join code") })
    }

    // MARK: - Two members at the same moment

    func testTwoMembersPickTheSameTurnAtOnceOnlyOneGetsIt() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob, carol], start: BenahTime.calendar.date(byAdding: .month, value: 1, to: BenahTime.today)!)
        func pick(_ p: Person) async -> String {
            do { try await p.service.chooseTurn(2, in: j.id); return "ok" }
            catch JamiyaError.turnTaken { return "taken" }
            catch { return "other: \(error)" }
        }
        async let b = pick(bob)
        async let c = pick(carol)
        let results = await [b, c].sorted()
        XCTAssertEqual(results, ["ok", "taken"], "one gets turn 2, the other sees 'That turn was just taken'")
        let after = try await alice.service.latest(j.id)
        XCTAssertEqual(after.turns.values.filter { $0 == 2 }.count, 1)
        XCTAssertEqual(Set(after.turns.values).count, after.turns.count, "no turn held twice")
    }

    func testEveryoneCanPayAtTheSameMomentAndNoPaymentIsLost() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol"),
            dave = try await person("Dave")
        let j = try await waitingGroup(host: alice, others: [bob, carol, dave])
        await bob.service.autoStartIfDue(j.id)
        let checked3 = try await alice.service.latest(j.id).status
        XCTAssertEqual(checked3, .active)

        await withTaskGroup(of: Void.self) { group in
            for p in [alice, bob, carol, dave] {
                group.addTask { @MainActor in try? await p.service.pay(j.id, method: .applePay) }
            }
        }
        let after = try await alice.service.latest(j.id)
        XCTAssertEqual(after.paidCount, 4, "all four simultaneous payments kept: \(after.paidThisRound)")
        // Rules: nobody can list every payment (each person only reads their own records).
        do { _ = try await bob.user.store.list(PaymentRecord.self, in: FirestorePath.payments); XCTFail("listed all payments") } catch {}
        do { try await bob.service.pay(j.id, method: .card); XCTFail("paid twice") } catch JamiyaError.alreadyPaid {}
    }

    func testAutoStartRunsOnceWhenTwoMembersOpenItTogether() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob, carol])
        try await alice.service.chooseTurn(1, in: j.id)
        async let x: Void = bob.service.autoStartIfDue(j.id)
        async let y: Void = carol.service.autoStartIfDue(j.id)
        _ = await (x, y)
        let after = try await alice.service.latest(j.id)
        XCTAssertEqual(after.status, .active)
        XCTAssertEqual(after.currentRound, 1)
        XCTAssertEqual(after.turns[alice.id], 1, "a chosen turn is kept")
        XCTAssertEqual(Set(after.turns.values), [1, 2, 3])
        let started = try await notifications(of: alice).filter { $0.title.hasSuffix("has started") }
        XCTAssertEqual(started.count, 1, "one 'has started' notice, not one per member")
    }

    // MARK: - Running rounds

    func testHostMarksPaidRemindsAndRunsAllRoundsToCompletion() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob, carol])
        await alice.service.autoStartIfDue(j.id)
        do { try await bob.service.markPaidOutside(carol.id, in: j.id); XCTFail("only host") } catch JamiyaError.notHost {}
        try await alice.service.markPaidOutside(carol.id, in: j.id)
        let checked4 = try await notifications(of: carol)
        XCTAssertTrue(checked4.contains { $0.kind == .paymentReceived })
        let current = try await alice.service.latest(j.id)
        await alice.service.remind([bob.id], in: current)
        let checked5 = try await notifications(of: bob)
        XCTAssertTrue(checked5.contains { $0.kind == .reminder })

        try await alice.service.nextRound(j.id)
        var after = try await alice.service.latest(j.id)
        XCTAssertEqual(after.currentRound, 2)
        XCTAssertTrue(after.paidThisRound.isEmpty, "payments reset each round")
        try await alice.service.nextRound(j.id)
        try await alice.service.nextRound(j.id)
        after = try await alice.service.latest(j.id)
        XCTAssertEqual(after.status, .completed)
        let checked6 = try await notifications(of: bob)
        XCTAssertTrue(checked6.contains { $0.title.hasSuffix("is complete") })
    }

    func testDirectAndGroupSwaps() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob, carol])
        try await alice.service.chooseTurn(1, in: j.id)
        try await bob.service.chooseTurn(2, in: j.id)
        try await carol.service.chooseTurn(3, in: j.id)
        await alice.service.autoStartIfDue(j.id)

        // Direct: Carol (3) asks Bob (2).
        var live = try await carol.service.latest(j.id)
        try await carol.service.requestDirectSwap(in: live, with: bob.id, message: "please", existing: [])
        var requests = try await bob.user.store.list(SwapRequest.self, in: FirestorePath.swapRequests(of: j.id))
        try await bob.service.respond(to: requests[0], accept: true, in: j.id)
        live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns[carol.id], 2)
        XCTAssertEqual(live.turns[bob.id], 3)

        // Group: Bob (3) asks for an earlier turn; only Carol (2) can swap (Alice's round 1 is running).
        try await bob.service.requestGroupSwap(in: live, wantsLater: false, message: "", existing: [])
        requests = try await carol.user.store.list(SwapRequest.self, in: FirestorePath.swapRequests(of: j.id))
        let group = try XCTUnwrap(requests.first { $0.kind == .group })
        XCTAssertEqual(group.toUserIds, [carol.id])
        try await carol.service.respond(to: group, accept: true, in: j.id)
        let answered = try await bob.user.store.get(SwapRequest.self, at: "\(FirestorePath.swapRequests(of: j.id))/\(group.id)")
        XCTAssertEqual(answered?.acceptedIds, [carol.id])
        try await bob.service.completeGroupSwap(try XCTUnwrap(answered), with: carol.id, in: j.id)
        live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns[bob.id], 2)
        XCTAssertEqual(live.turns[carol.id], 3)
    }

    // MARK: - Live sync and privacy

    func testChangesShowUpLiveForOtherMembers() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob], size: 3,
                                       start: BenahTime.calendar.date(byAdding: .month, value: 1, to: BenahTime.today)!)
        let seen = expectation(description: "Bob sees Alice's edit live")
        let watcher = Task { @MainActor in
            for try await item in bob.service.watch(j.id) where item?.name == "Renamed live" {
                seen.fulfill(); break
            }
        }
        try await Task.sleep(for: .milliseconds(500))
        try await alice.service.updateDetails(j.id, name: "Renamed live", description: "", memberCount: 3,
                                              monthly: Money(dinars: 50), startDate: j.startDate!)
        await fulfillment(of: [seen], timeout: 10)
        watcher.cancel()
        _ = carol
    }

    func testNonMembersCannotReadOrChangeAnActiveJamiya() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol"),
            eve = try await person("Eve")
        let j = try await waitingGroup(host: alice, others: [bob, carol])
        await alice.service.autoStartIfDue(j.id)
        do { _ = try await eve.user.store.get(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(j.id)"); XCTFail("read allowed") } catch {}
        do { try await eve.service.markPaidOutside(eve.id, in: j.id); XCTFail("write allowed") } catch {}
        let mine = try await eve.user.store.list(Jamiya.self, in: FirestorePath.jamiyas, whereArray: "memberIds", contains: eve.id)
        XCTAssertTrue(mine.isEmpty)
    }

    func testLeaveRemoveAndDeleteBeforeStart() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let start = BenahTime.calendar.date(byAdding: .month, value: 1, to: BenahTime.today)!
        let j = try await waitingGroup(host: alice, others: [bob, carol], start: start)
        try await bob.service.chooseTurn(2, in: j.id)
        try await bob.service.leave(j.id)
        var after = try await alice.service.latest(j.id)
        XCTAssertFalse(after.memberIds.contains(bob.id))
        XCTAssertNil(after.turns[bob.id], "Bob's turn is free again")
        try await alice.service.removeMember(carol.id, from: j.id)
        after = try await alice.service.latest(j.id)
        XCTAssertEqual(after.memberIds, [alice.id])
        try await alice.service.delete(j.id)
        let mine = try await alice.user.store.list(Jamiya.self, in: FirestorePath.jamiyas, whereArray: "memberIds", contains: alice.id)
        XCTAssertFalse(mine.contains { $0.id == j.id }, "deleted Jam'iya is gone from the host's list")
        let code = try? await alice.user.store.get(JoinCode.self, at: FirestorePath.joinCode(JamiyaService.normalised(j.joinCode)))
        XCTAssertNil(code ?? nil, "its join code is removed too")
    }
}

// MARK: - Reminders, turn changes, waiting-room swaps, devices (Dec 2026)

extension FirebaseSyncTests {

    /// Host + `joined` (accepted) + `pending` (invited, not answered), starting in a month.
    private func groupWithInvites(host: Person, joined: [Person], pending: [Person]) async throws -> Jamiya {
        let j = try await host.service.create(name: "Rem \(UUID().uuidString.prefix(4))", description: "",
                                              memberCount: 1 + joined.count + pending.count,
                                              monthly: Money(dinars: 50), startDate: nextMonth)
        try await host.service.invite((joined + pending).map(\.id), to: j.id)
        for p in joined { try await p.service.acceptInvitation(j.id) }
        return try await host.service.latest(j.id)
    }

    private var nextMonth: Date { BenahTime.calendar.date(byAdding: .month, value: 1, to: BenahTime.today)! }

    private func swaps(_ p: Person, _ jamiyaId: String) async throws -> [SwapRequest] {
        try await p.user.store.list(SwapRequest.self, in: FirestorePath.swapRequests(of: jamiyaId))
    }

    func testReminderSendsNotificationAndServerEnforces30MinuteCooldown() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await groupWithInvites(host: alice, joined: [carol], pending: [bob])

        let first = try await alice.service.remindInvitation(bob.id, in: j.id)
        XCTAssertEqual(first, .sent)
        let notes = try await notifications(of: bob)
        let reminder = try XCTUnwrap(notes.first { $0.kind == .invitationReminder })
        XCTAssertEqual(reminder.fromUserId, alice.id)
        XCTAssertEqual(reminder.groupId, j.id)
        XCTAssertFalse(reminder.title.contains("BHD"), "no amounts on the lock screen")

        // Stamp is server time.
        let stampRead = try await alice.user.store.get(InviteReminder.self, at: FirestorePath.inviteReminder(j.id, bob.id))
        let stamp = try XCTUnwrap(stampRead)
        XCTAssertLessThan(abs(stamp.lastSentAt.timeIntervalSinceNow), 60)

        // Again straight away: the app says "too soon".
        let second = try await alice.service.remindInvitation(bob.id, in: j.id)
        guard case .tooSoon = second else { return XCTFail("cooldown") }
        // A modified app skipping the check: the server refuses it.
        let note = AppNotification(id: UUID().uuidString, kind: .invitationReminder, module: .jamiya, title: "Again",
                                   body: "", groupId: j.id, fromUserId: alice.id)
        do {
            try await alice.user.store.writeTogether([
                BatchWrite(path: FirestorePath.inviteReminder(j.id, bob.id),
                           value: InviteReminder(id: bob.id, lastSentAt: .now, sentBy: alice.id), serverTimeFields: ["lastSentAt"]),
                BatchWrite(path: NotificationService.path(bob.id, note.id), value: note),
            ])
            XCTFail("server must refuse a reminder within 30 minutes")
        } catch {}
        let count = try await notifications(of: bob).filter { $0.kind == .invitationReminder }.count
        XCTAssertEqual(count, 1, "exactly one reminder delivered")

        // Only the host; only people who haven't answered.
        do { _ = try await carol.service.remindInvitation(bob.id, in: j.id); XCTFail("only host") } catch JamiyaError.notHost {}
        do { _ = try await alice.service.remindInvitation(carol.id, in: j.id); XCTFail("joined") } catch JamiyaError.notInvited {}
        try await bob.service.declineInvitation(j.id)
        do { _ = try await alice.service.remindInvitation(bob.id, in: j.id); XCTFail("declined") } catch JamiyaError.notInvited {}
    }

    func testChangingTurnBeforeStartReleasesOldTurnAtomically() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob, carol], start: nextMonth)
        try await bob.service.chooseTurn(1, in: j.id)
        try await carol.service.chooseTurn(3, in: j.id)

        try await bob.service.chooseTurn(2, in: j.id)           // 1 → 2
        var live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns[bob.id], 2)
        XCTAssertNil(live.recipient(ofRound: 1), "old turn released")
        do { try await bob.service.chooseTurn(3, in: j.id); XCTFail("Carol's") } catch JamiyaError.turnTaken {}

        // Bob and Carol both move to the free turn 1 at the same moment.
        func move(_ p: Person) async -> String {
            do { try await p.service.chooseTurn(1, in: j.id); return "ok" }
            catch JamiyaError.turnTaken { return "taken" } catch { return "other: \(error)" }
        }
        async let b = move(bob)
        async let c = move(carol)
        let results = await [b, c].sorted()
        XCTAssertEqual(results, ["ok", "taken"])
        live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns.values.filter { $0 == 1 }.count, 1)
        XCTAssertEqual(Set(live.turns.values).count, live.turns.count, "no turn held twice")
        XCTAssertEqual(live.turns.count, 2, "each still holds exactly one turn")
    }

    func testDirectTurnChangeClosesOnStartDay() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob")
        let j = try await waitingGroup(host: alice, others: [bob], size: 3)   // starts today, still waiting (1 free place)
        try await bob.service.chooseTurn(1, in: j.id)
        do { try await bob.service.chooseTurn(2, in: j.id); XCTFail("closed") } catch JamiyaError.turnChangeClosed {}
        let live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns[bob.id], 1)
    }

    func testWaitingRoomSwapDeclineCancelAndAccept() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob, carol], start: nextMonth)
        try await alice.service.chooseTurn(1, in: j.id)
        try await bob.service.chooseTurn(2, in: j.id)
        try await carol.service.chooseTurn(3, in: j.id)

        // Need a turn first.
        let dave = try await person("Dave")
        do { _ = try await dave.service.requestTurnSwap(1, in: j.id); XCTFail() } catch {}

        // Bob asks Alice for turn 1. No second request, no opposite request.
        let request = try await bob.service.requestTurnSwap(1, in: j.id)
        XCTAssertEqual(request.fromRound, 2)
        XCTAssertEqual(request.toRound, 1)
        XCTAssertEqual(request.toUserIds, [alice.id])
        do { _ = try await bob.service.requestTurnSwap(3, in: j.id); XCTFail() } catch JamiyaError.pendingRequest {}
        do { _ = try await alice.service.requestTurnSwap(2, in: j.id); XCTFail() } catch JamiyaError.swapConflict {}

        // Decline: nothing moves.
        try await alice.service.respond(to: request, accept: false, in: j.id)
        var live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns, [alice.id: 1, bob.id: 2, carol.id: 3])
        let bobNotes1 = try await notifications(of: bob)
        XCTAssertTrue(bobNotes1.contains { $0.kind == .swapDeclined })

        // Cancel: nothing moves, Carol is told.
        let toCarol = try await bob.service.requestTurnSwap(3, in: j.id)
        try await bob.service.cancel(toCarol, in: j.id)
        live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns, [alice.id: 1, bob.id: 2, carol.id: 3])
        let carolNotes = try await notifications(of: carol)
        XCTAssertTrue(carolNotes.contains { $0.kind == .swapCancelled })
        do { try await carol.service.respond(to: toCarol, accept: true, in: j.id); XCTFail("cancelled") } catch {}
        live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns[carol.id], 3)

        // Accept: exchanged in one transaction; both told; payout dates follow the turns.
        let again = try await bob.service.requestTurnSwap(1, in: j.id)
        try await alice.service.respond(to: again, accept: true, in: j.id)
        live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns, [alice.id: 2, bob.id: 1, carol.id: 3])
        XCTAssertEqual(live.date(ofRound: live.turns[bob.id]!), j.date(ofRound: 1), "schedule unchanged")
        let bobNotes = try await notifications(of: bob), aliceNotes = try await notifications(of: alice)
        XCTAssertTrue(bobNotes.contains { $0.kind == .swapAccepted })
        XCTAssertTrue(aliceNotes.contains { $0.kind == .swapAccepted })
    }

    func testSimultaneousSwapRequestsOnlyOneSwapHappensAndStaleOnesAreInvalidated() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob, carol], start: nextMonth)
        try await alice.service.chooseTurn(1, in: j.id)
        try await bob.service.chooseTurn(2, in: j.id)
        try await carol.service.chooseTurn(3, in: j.id)

        // Bob and Carol both ask Alice for turn 1 at the same moment.
        async let fromBob = bob.service.requestTurnSwap(1, in: j.id)
        async let fromCarol = carol.service.requestTurnSwap(1, in: j.id)
        let (rb, rc) = try await (fromBob, fromCarol)

        try await alice.service.respond(to: rb, accept: true, in: j.id)
        // Carol's request is now stale (Alice no longer holds turn 1): it can't be accepted.
        do { try await alice.service.respond(to: rc, accept: true, in: j.id); XCTFail("stale") } catch {}
        let live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns, [alice.id: 2, bob.id: 1, carol.id: 3])
        let closed = try await swaps(carol, j.id).first { $0.id == rc.id }
        XCTAssertEqual(closed?.status, .cancelled)
        XCTAssertEqual(closed?.invalidated, true)

        // Opposite requests at the same moment: at most one exchange ever happens.
        async let a = try? bob.service.requestTurnSwap(3, in: j.id)
        async let b = try? carol.service.requestTurnSwap(1, in: j.id)
        let made = await [a, b].compactMap { $0 }
        XCTAssertFalse(made.isEmpty)
        for r in made {
            let answerer = r.fromUserId == bob.id ? carol : bob
            try? await answerer.service.respond(to: r, accept: true, in: j.id)
        }
        let end = try await alice.service.latest(j.id)
        XCTAssertEqual(end.turns[alice.id], 2)
        XCTAssertEqual(Set([end.turns[bob.id], end.turns[carol.id]]), [1, 3], "one clean exchange, never two")
        XCTAssertEqual(Set(end.turns.values).count, 3)
    }

    func testDeviceRegisteredForOwnerOnlyAndRemovedOnSignOut() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob")
        await DeviceRegistry.register(userId: bob.id, store: bob.user.store)
        let path = FirestorePath.device(bob.id, DeviceRegistry.deviceId)
        let device = try await bob.user.store.get(RegisteredDevice.self, at: path)
        XCTAssertNotNil(device)
        XCTAssertNil(device?.pushToken, "no remote push token until remote push is enabled")
        do { _ = try await alice.user.store.get(RegisteredDevice.self, at: path); XCTFail("private") } catch {}
        await DeviceRegistry.unregister(userId: bob.id, store: bob.user.store)
        let gone = try? await bob.user.store.get(RegisteredDevice.self, at: path)
        XCTAssertNil(gone ?? nil)
    }
}
