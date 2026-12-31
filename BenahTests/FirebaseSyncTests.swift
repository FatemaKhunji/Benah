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

    /// Moves the start date back, so a late payment, a debt or the next round comes without waiting.
    private func moveDatesEarlier(_ host: Person, _ id: String, by component: Calendar.Component, _ value: Int) async throws {
        let jamiya = try await host.service.change(id) { jamiya in
            jamiya.startDate = jamiya.startDate.flatMap { BenahTime.calendar.date(byAdding: component, value: -value, to: $0) }
        }
        await host.service.moveOnIfDue(jamiya)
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

    /// A running group with turns alice 1, bob 2, carol 3… (in the order given).
    private func runningGroup(_ people: [Person]) async throws -> Jamiya {
        let j = try await waitingGroup(host: people[0], others: Array(people.dropFirst()))
        for (index, p) in people.enumerated() { try await p.service.chooseTurn(index + 1, in: j.id) }
        await people[0].service.autoStartIfDue(j.id)
        return try await people[0].service.latest(j.id)
    }

    private static let cash = PaymentDetails(method: .cash)
    private static let transfer = PaymentDetails(method: .bankTransfer, reference: " BT-77 ", screenshot: Data([1, 2, 3]))

    func testEveryoneCanPayAtTheSameMomentAndNoPaymentIsLost() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol"),
            dave = try await person("Dave")
        let j = try await runningGroup([alice, bob, carol, dave])
        XCTAssertEqual(j.ledgerStart, 1)
        XCTAssertEqual(Set((j.rulesAccepted ?? [:]).keys), [alice.id, bob.id, carol.id, dave.id])

        await withTaskGroup(of: Void.self) { group in
            for p in [bob, carol, dave] {
                group.addTask { @MainActor in try? await p.service.recordPayment(Self.transfer, for: p.id, round: 1, in: j.id) }
            }
        }
        var after = try await alice.service.latest(j.id)
        XCTAssertEqual(after.payments?.count, 3, "all three simultaneous payments kept")
        XCTAssertEqual(after.roundProgress.done, 0, "nothing counts before Alice confirms it")
        do { try await bob.service.recordPayment(Self.cash, for: bob.id, round: 1, in: j.id); XCTFail("sent twice") } catch JamiyaError.paymentWaiting {}
        do { try await alice.service.recordPayment(Self.cash, for: alice.id, round: 1, in: j.id); XCTFail("the receiver pays") } catch JamiyaError.notReady {}

        for payment in after.paymentsToAnswer(by: alice.id) {
            let proof = try await alice.service.proof(of: payment, in: j.id)
            XCTAssertEqual(proof?.reference, "BT-77")
            XCTAssertEqual(proof?.imageBase64, Data([1, 2, 3]).base64EncodedString())
            try await alice.service.answerPayment(payment.id, received: true, in: j.id)
        }
        after = try await alice.service.latest(j.id)
        XCTAssertEqual(after.roundProgress.done, 3)
        do { try await bob.service.recordPayment(Self.cash, for: bob.id, round: 1, in: j.id); XCTFail("paid twice") } catch JamiyaError.alreadyPaid {}
        // Another member can't open Bob's reference and screenshot.
        let bobs = try XCTUnwrap(after.payments?.values.first { $0.payerId == bob.id })
        do { _ = try await carol.service.proof(of: bobs, in: j.id); XCTFail("read Bob's proof") } catch {}
    }

    func testBenefitPayAndBankTransferNeedProofButCashDoesNot() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await runningGroup([alice, bob, carol])
        do {
            try await bob.service.recordPayment(PaymentDetails(method: .benefitPay, reference: "1"), for: bob.id, round: 1, in: j.id)
            XCTFail("no screenshot")
        } catch JamiyaError.proofNeeded {}
        try await bob.service.recordPayment(Self.cash, for: bob.id, round: 1, in: j.id)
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

    func testRejectedPaymentIsRecordedAgain() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await runningGroup([alice, bob, carol])
        try await bob.service.recordPayment(Self.transfer, for: bob.id, round: 1, in: j.id)
        var now = try await alice.service.latest(j.id)
        let first = try XCTUnwrap(now.paymentsToAnswer(by: alice.id).first)
        do { try await bob.service.answerPayment(first.id, received: true, in: j.id); XCTFail("confirmed his own") } catch JamiyaError.notHost {}
        try await alice.service.answerPayment(first.id, received: false, in: j.id)
        now = try await bob.service.latest(j.id)
        XCTAssertNotNil(now.currentShare(of: bob.id)?.rejected)
        let told = try await notifications(of: bob)
        XCTAssertTrue(told.contains { $0.title == "Alice didn't receive your payment" })
        try await bob.service.recordPayment(Self.transfer, for: bob.id, round: 1, in: j.id)
        now = try await alice.service.latest(j.id)
        XCTAssertEqual(now.paymentsToAnswer(by: alice.id).count, 1)
    }

    /// Alice got Bob's money in cash and says so herself: Bob sees it paid. Nobody else can say it for her.
    func testReceiverMarksCashAsReceived() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await runningGroup([alice, bob, carol])
        let share = try XCTUnwrap(j.ledger().share(round: 1, member: bob.id))
        for other in [bob, carol] {
            do { try await other.service.receiveCash(share, in: j.id); XCTFail("not the receiver") } catch JamiyaError.alreadyPaid {}
        }
        // The rules refuse it too, without the app's own check.
        do {
            _ = try await bob.service.change(j.id) { jamiya in
                jamiya.payments = ["x": JamiyaPayment(id: "x", kind: .share, round: 1, memberId: bob.id, payerId: bob.id,
                                                      receiverId: alice.id, method: .cash, status: .confirmed,
                                                      sentAt: .now, answeredAt: .now, answeredBy: alice.id)]
                jamiya.paymentEdited = "x"
            }
            XCTFail("the rules let Bob confirm his own cash")
        } catch {}

        try await alice.service.receiveCash(share, in: j.id)
        let seen = try await bob.service.latest(j.id)
        XCTAssertEqual(seen.payments?.count, 1)
        XCTAssertEqual(seen.currentShare(of: bob.id)?.isSettledForReceiver, true, "Bob sees it paid")
        let told = try await notifications(of: bob)
        XCTAssertTrue(told.contains { $0.title == "Alice received your cash payment" })
        do { try await alice.service.receiveCash(share, in: j.id); XCTFail("received twice") } catch JamiyaError.alreadyPaid {}
    }

    /// Writes one field as the emulator's owner (the rules don't apply), like the Firebase console.
    private func consoleSet(_ path: String, field: String, body: [String: Any]) async throws {
        var url = URLComponents(string: "http://\(EmulatorSupport.host):\(EmulatorSupport.firestorePort)/v1/projects/demo-benah/databases/(default)/documents/\(path)")!
        url.queryItems = [URLQueryItem(name: "updateMask.fieldPaths", value: field)]
        var request = URLRequest(url: url.url!)
        request.httpMethod = "PATCH"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["fields": body])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, path)
    }

    /// Alice doesn't answer Bob: she's reminded once, he reports it, and an admin sees the proof and decides.
    func testUnansweredPaymentIsRemindedReportedAndDecidedByAnAdmin() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await runningGroup([alice, bob, carol])
        try await bob.service.recordPayment(Self.transfer, for: bob.id, round: 1, in: j.id)
        let first = try await alice.service.latest(j.id)
        let payment = try XCTUnwrap(first.paymentsToAnswer(by: alice.id).first)
        let sent = ISO8601DateFormatter().string(from: .now.addingTimeInterval(-25 * 3600))
        try await consoleSet("jamiyas/\(j.id)", field: "payments.`\(payment.id)`.sentAt",
                             body: ["payments": ["mapValue": ["fields": [payment.id: ["mapValue": ["fields": ["sentAt": ["timestampValue": sent]]]]]]]])
        let aged = try await carol.service.latest(j.id)
        await carol.service.sendPaymentNotices(aged)
        await bob.service.sendPaymentNotices(aged)
        let reminders = try await notifications(of: alice).filter { $0.title == "Bob is waiting for your answer" }
        XCTAssertEqual(reminders.count, 1, "one phone sends it")
        XCTAssertEqual(reminders.first?.referenceId, JamiyaService.paymentReference(payment.id))

        // The admin account, added as in the console.
        let gina = try await person("Gina")
        try await consoleSet("admins/\(gina.id)", field: "name", body: ["name": ["stringValue": "Gina"]])
        var staff = gina.profile
        staff.role = .admin
        let admin = AdminService(store: gina.user.store, notifications: NotificationService(store: gina.user.store), admin: staff)

        var report = Report(id: Report.id(forPayment: payment.id, by: bob.id), reporterId: bob.id, reporterName: "Bob", module: .jamiya,
                            groupId: j.id, groupName: j.name, paymentId: payment.id, reason: ReportReason.paidNotConfirmed)
        // Saved with the group's hold, as the app does.
        try await bob.user.store.writeTogether([
            BatchWrite(path: "\(FirestorePath.reports)/\(report.id)", value: report),
            BatchWrite(path: FirestorePath.groupHold(j.id), value: GroupHold(id: j.id, reportId: report.id)),
        ])
        let proofPath = FirestorePath.paymentProof(j.id, payment.id)
        do { _ = try await gina.user.store.get(JamiyaPaymentProof.self, at: proofPath); XCTFail("read it before taking the report") } catch {}
        do { _ = try await admin.decide(report, received: false); XCTFail("decided before taking the report") } catch is AdminError {}
        report = try await admin.take(report)
        let proof = try await gina.user.store.get(JamiyaPaymentProof.self, at: proofPath)
        XCTAssertEqual(proof?.reference, "BT-77")

        let decided = try await admin.decide(report, received: false)
        XCTAssertEqual(decided.payments?[payment.id]?.status, .rejected)
        XCTAssertEqual(decided.payments.flatMap { $0[payment.id] }.map(decided.decidedByBenah), true)
        do { _ = try await admin.decide(report, received: true); XCTFail("decided twice") } catch is AdminError {}
        let bobs = try await notifications(of: bob), alices = try await notifications(of: alice)
        XCTAssertTrue(bobs.contains { $0.title == "Benah's team decided Alice didn't receive your payment" })
        XCTAssertTrue(alices.contains { $0.title == "Benah's team decided you didn't receive Bob's payment" })
        try await bob.service.recordPayment(Self.transfer, for: bob.id, round: 1, in: j.id)

        try await admin.resolve(report, outcome: .noAction, person: nil, length: .week, note: "")
        do { _ = try await gina.user.store.get(JamiyaPaymentProof.self, at: proofPath); XCTFail("still reads it") } catch {}
    }

    /// Remind: two fast taps send one, and after the 3 days it's the debt reminder.
    func testRemindOnceAnHourAndTheDebtReminderAfterThreeDays() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await runningGroup([alice, bob, carol])
        let bobs = try XCTUnwrap(j.ledger().share(round: 1, member: bob.id))
        async let first = alice.service.remindToPay([bobs], in: j)
        async let second = alice.service.remindToPay([bobs], in: j)
        let sent = await first.reminded + second.reminded
        XCTAssertEqual(sent, [bob.id])
        var reminders = try await notifications(of: bob).filter { $0.kind == .reminder }
        XCTAssertEqual(reminders.count, 1)

        // Bob was reminded less than an hour ago, Carol wasn't: only she gets one, about her debt.
        try await moveDatesEarlier(alice, j.id, by: .day, 4)
        let now = try await alice.service.latest(j.id)
        let shares = now.ledger().shares(inRound: 1)
        XCTAssertEqual(shares.filter(\.isDebt).count, 2)
        let reminded = await alice.service.remindToPay(shares, in: now)
        XCTAssertEqual(reminded.reminded, [carol.id])
        reminders = try await notifications(of: carol).filter { $0.kind == .reminder }
        XCTAssertEqual(reminders.map(\.title), ["Reminder: you still owe Alice"])
    }

    /// Bob receives round 2, Alice hosts, Carol hasn't paid: one reminder an hour between them.
    func testHostAndReceiverShareOneReminderAnHour() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await secondRound(alice, bob, carol)
        let carols = try XCTUnwrap(j.ledger().share(round: 2, member: carol.id))
        let limit = JamiyaRemindLimit.shared

        // Both at the same moment: only one gets through.
        async let host = alice.service.remindToPay([carols], in: j)
        async let receiver = bob.service.remindToPay([carols], in: j)
        let results = await [host, receiver]
        XCTAssertEqual(results.flatMap(\.reminded), [carol.id])
        XCTAssertEqual(results.filter(\.tooSoon).count, 1)
        let reminders = try await notifications(of: carol).filter { $0.jamiyaEvent == .paymentReminder }
        XCTAssertEqual(reminders.count, 1)
        // Each sees when the other reminded.
        XCTAssertNotNil(limit.next(carol.id, in: j.id, by: alice.id))
        XCTAssertNotNil(limit.next(carol.id, in: j.id, by: bob.id))

        // Never about the round they receive.
        let own = JamiyaShare(round: 2, memberId: bob.id, receiverId: bob.id, creditorId: bob.id, isDebt: false, state: .unpaid)
        let refused = await alice.service.remindToPay([own], in: j)
        XCTAssertEqual(refused.reminded, [])
    }

    /// Before the new rules are published: the host reminds as before, the receiver can't. Once
    /// they are, an open page switches by itself.
    func testRemindBeforeAndAfterTheSharedLimitIsLive() async throws {
        let rules = try Self.rules()
        let start = try XCTUnwrap(rules.range(of: "      // Payment and debt reminders sent with \"Remind\""))
        let end = try XCTUnwrap(rules.range(of: "      // The reference and screenshot of one payment"))
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await secondRound(alice, bob, carol)
        let alices = try XCTUnwrap(j.ledger().share(round: 2, member: alice.id))
        let carols = try XCTUnwrap(j.ledger().share(round: 2, member: carol.id))
        let limit = JamiyaRemindLimit.shared
        JamiyaRemindLimit.askAgain = .milliseconds(300)
        defer { JamiyaRemindLimit.askAgain = .seconds(60) }

        try await Self.use(rules: rules.replacingCharacters(in: start.lowerBound..<end.lowerBound, with: ""))
        do {
            let page = Task { await limit.follow(j.id, store: bob.user.store, for: bob.id) }
            defer { page.cancel() }
            try await Task.sleep(for: .seconds(1))
            XCTAssertFalse(limit.isShared(j.id), "the receiver's Remind is dimmed")
            let early = await bob.service.remindToPay([alices], in: j)
            XCTAssertEqual(early.reminded, [], "and does nothing")
            let host = await alice.service.remindToPay([carols], in: j)
            XCTAssertEqual(host.reminded, [carol.id])
            let again = await alice.service.remindToPay([carols], in: j)
            XCTAssertEqual(again, .init(reminded: [], tooSoon: true), "this phone's own limit")
            let sent = try await notifications(of: carol).filter { $0.jamiyaEvent == .paymentReminder }
            XCTAssertEqual(sent.count, 1)

            try await Self.use(rules: rules)
            for _ in 0..<50 where !limit.isShared(j.id) { try await Task.sleep(for: .milliseconds(100)) }
            XCTAssertTrue(limit.isShared(j.id), "switches by itself")
            let now = await bob.service.remindToPay([alices], in: j)
            XCTAssertEqual(now.reminded, [alice.id])
        } catch {
            try await Self.use(rules: rules)
            throw error
        }
    }

    /// Carol covered Bob, so he owes her: she can still remind him, once an hour.
    func testWhoeverCoveredCanRemind() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await runningGroup([alice, bob, carol])
        try await moveDatesEarlier(alice, j.id, by: .day, 4)
        do { try await carol.service.recordPayment(Self.cash, for: bob.id, round: 1, in: j.id); XCTFail("covered before her own") } catch JamiyaError.payOwnFirst {}
        try await carol.service.recordPayment(Self.cash, for: carol.id, round: 1, in: j.id)
        try await carol.service.recordPayment(Self.cash, for: bob.id, round: 1, in: j.id)
        let sent = try await alice.service.latest(j.id)
        let payment = try XCTUnwrap(sent.payments?.values.first { $0.kind == .cover })
        try await alice.service.answerPayment(payment.id, received: true, in: j.id)
        let now = try await alice.service.latest(j.id)
        let debt = try XCTUnwrap(now.ledger().debts(owedTo: carol.id).first)
        let first = await carol.service.remindToPay([debt], in: now)
        XCTAssertEqual(first.reminded, [bob.id])
        let stamp = try await alice.user.store.get(PaymentReminder.self, at: FirestorePath.paymentReminder(j.id, bob.id))
        XCTAssertEqual(stamp?.sentBy, carol.id)
        let host = await alice.service.remindToPay([debt], in: now)
        XCTAssertEqual(host, .init(reminded: [], tooSoon: true))
    }

    /// Round 2 of three, everyone's turn in order: alice, bob, carol.
    private func secondRound(_ people: Person...) async throws -> Jamiya {
        let j = try await runningGroup(people)
        try await moveDatesEarlier(people[0], j.id, by: .month, 1)
        let now = try await people[0].service.latest(j.id)
        XCTAssertEqual(now.currentRound, 2)
        return now
    }

    private static func rules() throws -> String {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "firebase/firestore.rules")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { throw XCTSkip("Can't read firestore.rules from here.") }
        return text
    }

    /// Changes the rules of the LOCAL emulator only.
    private static func use(rules: String) async throws {
        var request = URLRequest(url: URL(string: "http://\(EmulatorSupport.host):\(EmulatorSupport.firestorePort)/emulator/v1/projects/\(EmulatorSupport.projectID):securityRules")!)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["rules": ["files": [["name": "firestore.rules", "content": rules]]]])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    /// Nobody opens the Jam'iya: my list loading is enough to start the due round, once.
    func testARoundStartsWithoutOpeningTheJamiya() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await runningGroup([alice, bob, carol])
        let due = try await alice.service.change(j.id) { jamiya in
            jamiya.startDate = jamiya.startDate.flatMap { BenahTime.calendar.date(byAdding: .month, value: -1, to: $0) }
        }
        XCTAssertEqual(due.currentRound, 1)
        JamiyaReminders.userChanged(bob.profile)
        JamiyaReminders.jamiyasChanged([due], store: bob.user.store)
        JamiyaReminders.refresh()
        defer { JamiyaReminders.signedOut() }
        var now = due
        for _ in 0..<50 where now.currentRound == 1 || now.debtNoticeWeek == nil {
            try await Task.sleep(for: .milliseconds(200))
            now = try await alice.service.latest(j.id)
        }
        XCTAssertEqual(now.currentRound, 2)
        XCTAssertTrue(JamiyaReminders.due([now], me: bob.id).isEmpty, "nothing left to save")
        try await Task.sleep(for: .seconds(1))
        let started = try await notifications(of: carol).filter { $0.title.hasSuffix("round 2 has started") }
        XCTAssertEqual(started.count, 1)
    }

    /// Bob misses round 1, Carol covers him, then their debts cancel out in round 3,
    /// and the Jam'iya finishes by date with what is still owed.
    func testMissedPaymentCoverCancelOutAndFinish() async throws {
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await runningGroup([alice, bob, carol])
        await alice.service.remind([bob.id], in: j)
        let reminded = try await notifications(of: bob)
        XCTAssertTrue(reminded.contains { $0.kind == .reminder })

        try await moveDatesEarlier(alice, j.id, by: .day, 4)
        await carol.service.sendAutomaticNotices(j.id)
        var now = try await alice.service.latest(j.id)
        XCTAssertEqual(now.ledger().debts(owedTo: alice.id).map(\.memberId).sorted(), [bob.id, carol.id].sorted())
        await alice.service.sendAutomaticNotices(j.id)
        let owes = try await notifications(of: bob).filter { $0.title == "You now owe Alice" }
        XCTAssertEqual(owes.count, 1, "sent once, whoever opens it")
        XCTAssertEqual(owes.first?.referenceId, JamiyaService.moneyOwedReference)

        // Carol pays back her own debt and covers Bob.
        try await carol.service.recordPayment(Self.cash, for: carol.id, round: 1, in: j.id)
        try await carol.service.recordPayment(Self.cash, for: bob.id, round: 1, in: j.id)
        now = try await alice.service.latest(j.id)
        for payment in now.paymentsToAnswer(by: alice.id) {
            try await alice.service.answerPayment(payment.id, received: true, in: j.id)
        }
        now = try await bob.service.latest(j.id)
        XCTAssertEqual(now.ledger().debts(of: bob.id).map(\.creditorId), [carol.id])
        XCTAssertTrue(now.ledger().debts(owedTo: alice.id).isEmpty)
        // With a debt Bob can't move to an earlier turn (there is none left here, so: ask to be earlier).
        do { try await bob.service.requestGroupSwap(in: now, wantsLater: false, message: "", existing: []); XCTFail("moved earlier") } catch JamiyaError.debtBlocksEarlierTurn {}

        // Round 2: Bob's turn. Carol owes Bob this round and Bob owes Carol: they cancel out.
        try await moveDatesEarlier(alice, j.id, by: .month, 1)
        now = try await alice.service.latest(j.id)
        XCTAssertEqual(now.currentRound, 2)
        XCTAssertEqual(now.currentShare(of: carol.id)?.state, .cancelled(round: 1))
        XCTAssertTrue(now.ledger().debts(of: bob.id).isEmpty)
        let cancelled = try await notifications(of: carol)
        XCTAssertTrue(cancelled.contains { $0.title == "Your debt with Bob cancelled out" })

        // Another month: round 3 is over too (4 days late), so it finishes with what is still owed.
        try await moveDatesEarlier(alice, j.id, by: .month, 1)
        now = try await bob.service.latest(j.id)
        XCTAssertEqual(now.status, .completed)
        XCTAssertFalse(now.ledger().openDebts.isEmpty)
        let done = try await notifications(of: bob)
        XCTAssertTrue(done.contains { $0.title.hasSuffix("is complete") })

        // Still owed after the last round: repay one, forgive the other.
        let toCarol = try XCTUnwrap(now.ledger().debts(of: bob.id).first { $0.creditorId == carol.id })
        try await bob.service.recordPayment(Self.transfer, for: bob.id, round: toCarol.round, in: j.id)
        now = try await carol.service.latest(j.id)
        let repayment = try XCTUnwrap(now.paymentsToAnswer(by: carol.id).first)
        XCTAssertEqual(repayment.kind, .repayment)
        XCTAssertFalse(now.ledger().debts(of: bob.id).isEmpty, "closes only once Carol confirms")
        try await carol.service.answerPayment(repayment.id, received: true, in: j.id)
        for debt in try await carol.service.latest(j.id).ledger().debts(owedTo: carol.id) {
            try await carol.service.forgive(debt, in: j.id)
        }
        now = try await carol.service.latest(j.id)
        XCTAssertTrue(now.ledger().debts(owedTo: carol.id).isEmpty)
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
        do {
            try await alice.service.updateDetails(j.id, name: "Renamed", description: "", memberCount: 3,
                                                  monthly: Money(dinars: 50), startDate: j.startDate!)
            XCTFail("Bob is in: the details are locked")
        } catch JamiyaError.detailsLocked {}
        try await alice.service.change(j.id) { $0.name = "Renamed live" }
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
        do { try await eve.service.recordPayment(Self.cash, for: eve.id, round: 1, in: j.id); XCTFail("write allowed") } catch {}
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
        let alice = try await person("Alice"), bob = try await person("Bob"), carol = try await person("Carol")
        let j = try await waitingGroup(host: alice, others: [bob], size: 3)   // starts today, 1 free place
        try await bob.service.chooseTurn(3, in: j.id)
        try await bob.service.chooseTurn(1, in: j.id)   // still open: it can't start until everyone has joined
        try await alice.service.invite([carol.id], to: j.id)
        try await carol.service.acceptInvitation(j.id)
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

        // Accept: exchanged in one transaction; only Bob is told (Alice accepted it herself); payout dates follow the turns.
        let again = try await bob.service.requestTurnSwap(1, in: j.id)
        try await alice.service.respond(to: again, accept: true, in: j.id)
        live = try await alice.service.latest(j.id)
        XCTAssertEqual(live.turns, [alice.id: 2, bob.id: 1, carol.id: 3])
        XCTAssertEqual(live.date(ofRound: live.turns[bob.id]!), j.date(ofRound: 1), "schedule unchanged")
        let bobNotes = try await notifications(of: bob), aliceNotes = try await notifications(of: alice)
        XCTAssertTrue(bobNotes.contains { $0.kind == .swapAccepted })
        XCTAssertFalse(aliceNotes.contains { $0.kind == .swapAccepted })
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
