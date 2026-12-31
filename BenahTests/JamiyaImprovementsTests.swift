// JamiyaImprovementsTests.swift
// Pure logic for reminders, device notifications, turn changes and swap requests.

import XCTest
@testable import Benah

final class JamiyaImprovementsTests: XCTestCase {

    private func jamiya(status: Jamiya.Status = .waiting, start: Date, turns: [String: Int], round: Int = 0) -> Jamiya {
        var j = Jamiya(id: "j", name: "Family", description: "", hostId: "a", memberIds: Array(turns.keys),
                       memberCount: 3, monthlyContribution: Money(dinars: 50), status: status, joinCode: "J-1",
                       startDate: start)
        j.turns = turns
        j.currentRound = round
        return j
    }
    private var nextMonth: Date { BenahTime.calendar.date(byAdding: .month, value: 1, to: BenahTime.today)! }

    // Two-way calculator

    func testMonthlyFromPayout() {
        XCTAssertEqual(JamiyaRules.monthly(forPayout: Money(dinars: 1000), members: 4), Money(dinars: 250))
        // The least payout for 3 members is BHD 30 (3 × BHD 10).
        XCTAssertEqual(JamiyaRules.monthly(forPayout: Money(dinars: 30), members: 3), JamiyaRules.minMonthly)
        // Doesn't divide evenly: rounded up, so the payout is never less than what was typed.
        let monthly = JamiyaRules.monthly(forPayout: Money(dinars: 1000), members: 3)
        XCTAssertEqual(monthly, Money(fils: 333_334))
        XCTAssertGreaterThanOrEqual(monthly * 3, Money(dinars: 1000))
    }

    func testAPayoutIsShownWithoutTheRoundingFils() {
        func shown(_ fils: Int, _ members: Int) -> Int { (Money(fils: fils) * members).shownPayout(members: members).fils }
        XCTAssertEqual(shown(333_334, 3), 1_000_000)
        // Any whole payout, any size of group: exactly what was typed.
        for members in 3...24 {
            for dinars in [240, 500, 1000, 9_999] {
                let monthly = JamiyaRules.monthly(forPayout: Money(dinars: dinars), members: members)
                XCTAssertEqual(shown(monthly.fils, members), dinars * 1000, "\(dinars) for \(members)")
            }
        }
        // Real fils stay.
        XCTAssertEqual(shown(33_500, 3), 100_500)
        XCTAssertEqual(shown(50_001, 3), 150_003)
        XCTAssertEqual(shown(50_000, 3), 150_000)
        XCTAssertEqual(Money.zero.shownPayout(members: 3), .zero)
    }

    // Reminders

    func testReminderCooldownMessage() {
        let now = Date()
        XCTAssertNil(ReminderCooldown.remaining(lastSentAt: now.addingTimeInterval(-31 * 60), now: now))
        let left = ReminderCooldown.remaining(lastSentAt: now.addingTimeInterval(-10 * 60), now: now)
        XCTAssertEqual(left ?? 0, 20 * 60, accuracy: 1)
        let message = ReminderCooldown.message(name: "Ahmed", lastSentAt: now.addingTimeInterval(-10 * 60), now: now)
        XCTAssertTrue(message.contains("Ahmed"))
        XCTAssertTrue(message.contains("10 minutes ago"))
        XCTAssertTrue(message.contains("20 minutes"))
    }

    // Device notifications

    func testLockScreenTextNeverShowsAmounts() {
        XCTAssertEqual(DeviceNotificationContent.safe("Huda paid BHD 50.000"), "Open Benah to see the details.")
        XCTAssertEqual(DeviceNotificationContent.safe("Pay 50.000 by Thursday"), "Open Benah to see the details.")
        XCTAssertEqual(DeviceNotificationContent.safe("Huda invited you to Family"), "Huda invited you to Family")
        let pay = AppNotification(id: "p", kind: .paymentReceived, module: .jamiya, title: "Paid", body: "")
        XCTAssertEqual(DeviceNotificationContent.make(for: pay)?.title, "Payment update", "from an app without `event`")
        let due = AppNotification(id: "d", kind: .paymentDue, module: .jamiya, title: "Pay BHD 50.000", body: "")
        XCTAssertNil(DeviceNotificationContent.make(for: due), "may repeat the phone's own reminder")
        let invite = AppNotification(id: "i", kind: .invitation, module: .jamiya, title: "Huda invited you", body: "BHD 50", groupId: "g")
        XCTAssertEqual(DeviceNotificationContent.make(for: invite)?.title, "New Jam'iya invitation")
        XCTAssertEqual(DeviceNotificationContent.make(for: invite)?.body, "Huda invited you")
        XCTAssertEqual(DeviceNotificationContent.userInfo(for: invite)["groupId"], "g")
        let reminder = AppNotification(id: "r", kind: .reminder, module: .lammah, title: "Huda is waiting for your days",
                                       body: "Pick the days you're free for Dinner.", groupId: "g")
        XCTAssertEqual(DeviceNotificationContent.make(for: reminder)?.body,
                       "Huda is waiting for your days\nPick the days you're free for Dinner.")
    }

    func testInvitationBannerNamesItsOwnModule() {
        func title(_ module: Module?) -> String? {
            DeviceNotificationContent.make(for: AppNotification(id: "i", kind: .invitation, module: module,
                                                                title: "Huda invited you to Whatever", body: ""))?.title
        }
        XCTAssertEqual(title(.jamiya), "New Jam'iya invitation")
        XCTAssertEqual(title(.lammah), "New Lammah invitation")
        // A Qattah collection sends an invitation to accept. Being added to a split says "New Qattah".
        XCTAssertEqual(title(.qattah), "New Qattah invitation")
        let added = AppNotification(id: "q", kind: .paymentDue, module: .qattah, title: "Huda added you to Whatever", body: "")
        XCTAssertEqual(DeviceNotificationContent.make(for: added)?.title, "New Qattah")
        XCTAssertEqual(title(nil), "New invitation")
    }

    func testLocalNotifierAnnouncesOnlyNewUnreadRecentItemsOnce() {
        let now = Date()
        func note(_ id: String, _ kind: AppNotification.Kind = .swapRequest, age: TimeInterval = 5, read: Bool = false) -> AppNotification {
            var n = AppNotification(id: id, kind: kind, module: .jamiya, title: "t", body: "")
            n.createdAt = now.addingTimeInterval(-age)
            n.isRead = read
            return n
        }
        let items = [note("new"), note("seen"), note("read", read: true), note("old", age: 3600), note("general", .general)]
        XCTAssertTrue(LocalNotifier.toAnnounce(items, seen: [], isFirstSnapshot: true, now: now).isEmpty,
                      "first launch: no flood of old banners")
        XCTAssertEqual(LocalNotifier.toAnnounce(items, seen: ["seen"], isFirstSnapshot: false, now: now).map(\.id), ["new"])
    }

    // Payments, debts and rounds on the device

    private func event(_ event: JamiyaEvent?, _ id: String = "n", in jamiya: String = "g", module: Module? = .jamiya,
                       kind: AppNotification.Kind = .general, title: String = "Sara recorded a payment", reference: String? = nil) -> AppNotification {
        AppNotification(id: id, kind: kind, module: module, title: title, body: "BHD 50.000", groupId: jamiya,
                        referenceId: reference, event: event?.rawValue)
    }

    func testJamiyaEventsAreAnnouncedWithoutAmounts() {
        for item in JamiyaEvent.allCases {
            let text = DeviceNotificationContent.make(for: event(item))
            XCTAssertEqual(text?.title, item.headline)
            XCTAssertEqual(text?.body, "Sara recorded a payment")
            XCTAssertEqual(DeviceNotificationContent.make(for: event(item, title: "Pay BHD 50.000"))?.body, "Open Benah to see the details.")
        }
        // Only Jam'iya: the others keep what they had.
        XCTAssertNil(DeviceNotificationContent.make(for: event(.debt, module: .lammah)))
        XCTAssertNil(DeviceNotificationContent.make(for: event(nil)), "other general ones stay in the list")
        XCTAssertEqual(DeviceNotificationContent.make(for: event(.turnsChanged, kind: .swapAccepted))?.title, "Turns changed")
    }

    func testAnUnknownEventStillReads() throws {
        var note = event(nil, kind: .paymentReceived)
        note.event = "somethingNew"
        let read = try JSONDecoder().decode(AppNotification.self, from: JSONEncoder().encode(note))
        XCTAssertNil(read.jamiyaEvent)
        XCTAssertEqual(DeviceNotificationContent.make(for: read)?.title, "Payment update")
    }

    func testSeveralEventsAtOnceDontFlood() {
        let reference = JamiyaService.paymentReference("p1")
        let items = [event(.roundStarted, "round"), event(.completed, "done"), event(.debt, "debt"),
                     event(.paymentToCheck, "a", reference: reference), event(.paymentToCheck, "b", reference: "payment:p2"),
                     event(.roundStarted, "other", in: "g2")]
        let alerts = LocalNotifier.alerts(for: items)
        XCTAssertEqual(alerts.map(\.notification.id), ["a", "debt", "other"], "two at most for one Jam'iya")
        XCTAssertEqual(alerts[0].text?.body, "Sara recorded a payment, and 1 more")
        XCTAssertEqual(alerts[0].userInfo["referenceId"], "", "two payments: opens the Jam'iya")
        XCTAssertEqual(LocalNotifier.alerts(for: [items[3]])[0].userInfo["referenceId"], reference)
    }

    func testThePhonesOwnReminderIsNotRepeated() {
        func says(_ item: JamiyaEvent, shown: [String] = [], coming: [String] = []) -> Bool {
            LocalNotifier.phoneAlreadySays(event(item), shown: shown, coming: coming)
        }
        XCTAssertTrue(says(.paymentLate, shown: ["jamiya-g-round-2-late"]))
        XCTAssertTrue(says(.paymentLate, coming: ["jamiya-g-round-2-late"]))
        XCTAssertFalse(says(.paymentLate, coming: ["jamiya-g2-round-2-late", "jamiya-g-round-2-today"]))
        XCTAssertTrue(says(.weeklyDebtReminder, coming: ["jamiya-g-round-1-debt-2972"]))
        XCTAssertTrue(says(.roundStarted, shown: ["jamiya-g-round-2-today"]))
        XCTAssertFalse(says(.roundStarted, coming: ["jamiya-g-round-2-today"]))
        XCTAssertFalse(says(.paymentReminder, shown: ["jamiya-g-round-2-late"]), "a person tapped Remind")
    }

    @MainActor
    func testTappingAPaymentToCheckOpensThatPayment() {
        let router = NotificationRouter.shared
        router.open(userInfo: ["groupId": "g1", "module": "jamiya", "referenceId": JamiyaService.paymentReference("p1")])
        XCTAssertEqual(router.pendingJamiyaId, "g1")
        XCTAssertEqual(router.pendingPayment?.paymentId, "p1")
        XCTAssertEqual(router.pendingPayment?.jamiyaId, "g1")
        router.pendingMoneyOwedJamiyaId = nil
        router.open(userInfo: ["groupId": "g1", "module": "jamiya", "referenceId": JamiyaService.moneyOwedReference])
        XCTAssertEqual(router.pendingMoneyOwedJamiyaId, "g1")
        XCTAssertNil(router.pendingPayment)
        router.pendingMoneyOwedJamiyaId = nil
        router.pendingJamiyaId = nil
    }

    @MainActor
    func testTappingANotificationOpensItsJamiya() {
        let router = NotificationRouter.shared
        router.pendingJamiyaId = nil
        router.open(userInfo: ["groupId": "g1", "module": "jamiya"])
        XCTAssertEqual(router.pendingJamiyaId, "g1")
        router.pendingJamiyaId = nil
        router.open(userInfo: ["groupId": "", "module": "jamiya"])
        XCTAssertNil(router.pendingJamiyaId)
    }

    @MainActor
    func testTappingAQattahNotificationOpensThatQattah() {
        let router = NotificationRouter.shared
        router.pendingJamiyaId = nil
        router.pendingQattahId = nil
        router.open(userInfo: ["groupId": "q1", "module": "qattah"])
        XCTAssertEqual(router.pendingQattahId, "q1")
        XCTAssertNil(router.pendingJamiyaId, "a Qattah never opens the Jam'iya tab")
        router.pendingQattahId = nil
        router.open(userInfo: ["groupId": "l1", "module": "lammah"])
        XCTAssertNil(router.pendingQattahId)
        XCTAssertNil(router.pendingJamiyaId, "Lammah isn't built yet: only its tab opens")
    }

    // Turn changes

    func testDirectTurnChangeOnlyBeforeStartDay() {
        XCTAssertTrue(jamiya(start: nextMonth, turns: ["a": 1]).allowsDirectTurnChange())
        XCTAssertFalse(jamiya(start: BenahTime.today, turns: ["a": 1, "b": 2, "c": 3]).allowsDirectTurnChange(), "start day (Bahrain), full")
        XCTAssertTrue(jamiya(start: BenahTime.today, turns: ["a": 1]).allowsDirectTurnChange(), "start day but places still open")
        XCTAssertFalse(jamiya(status: .active, start: nextMonth, turns: ["a": 1], round: 1).allowsDirectTurnChange())
    }

    // Swap requests

    func testSwapRequestBecomesInvalidWhenTurnsChange() {
        let j = jamiya(start: nextMonth, turns: ["a": 1, "b": 2])
        var r = SwapRequest(id: "r", fromUserId: "b", toUserIds: ["a"], kind: .direct, fromRound: 2, toRound: 1)
        XCTAssertTrue(r.isStillValid(in: j))
        XCTAssertFalse(r.isStillValid(in: jamiya(start: nextMonth, turns: ["a": 3, "b": 2])), "Alice moved")
        XCTAssertFalse(r.isStillValid(in: jamiya(start: nextMonth, turns: ["a": 1, "b": 3])), "Bob moved")
        r.status = .declined
        XCTAssertFalse(r.isStillValid(in: j))
        // Active rotation: a turn already paid out can't be swapped.
        let active = jamiya(status: .active, start: BenahTime.today, turns: ["a": 1, "b": 2], round: 1)
        let intoPaid = SwapRequest(id: "s", fromUserId: "b", toUserIds: ["a"], kind: .direct, fromRound: 2, toRound: 1)
        XCTAssertFalse(intoPaid.isStillValid(in: active))
        XCTAssertFalse(intoPaid.isStillValid(in: jamiya(status: .completed, start: BenahTime.today, turns: ["a": 1, "b": 2], round: 3)))
    }

    func testDuplicateAndOppositeRequestsAreBlocked() {
        let j = jamiya(start: nextMonth, turns: ["a": 1, "b": 2, "c": 3])
        let bobToAlice = SwapRequest(id: "r", fromUserId: "b", toUserIds: ["a"], kind: .direct, fromRound: 2, toRound: 1)
        XCTAssertEqual(JamiyaService.swapConflict([bobToAlice], from: "b", to: "c", in: j), .pendingRequest)
        XCTAssertEqual(JamiyaService.swapConflict([bobToAlice], from: "a", to: "b", in: j), .swapConflict)
        XCTAssertNil(JamiyaService.swapConflict([bobToAlice], from: "c", to: "a", in: j))
        let stale = jamiya(start: nextMonth, turns: ["a": 3, "b": 2, "c": 1])
        XCTAssertNil(JamiyaService.swapConflict([bobToAlice], from: "b", to: "c", in: stale), "stale requests don't block")
    }

    func testAnsweredGroupRequestDoesNotBlockAskingTheAsker() {
        let j = jamiya(start: nextMonth, turns: ["a": 1, "b": 2, "c": 3])
        // Alice (#1) asked anyone later; Bob declined. Bob can still ask Alice directly.
        let aliceLater = SwapRequest(id: "g", fromUserId: "a", toUserIds: ["b", "c"], kind: .group,
                                     fromRound: 1, wantsLater: true, acceptedIds: [], declinedIds: ["b"])
        XCTAssertNil(JamiyaService.swapConflict([aliceLater], from: "b", to: "a", in: j))
        XCTAssertEqual(JamiyaService.swapConflict([aliceLater], from: "c", to: "a", in: j), .swapConflict)
    }
}
