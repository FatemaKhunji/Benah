// JamiyaRemindersTests.swift
// Which phone reminders wait for me, and the words used for rounds, swaps and unpaid payments.

import XCTest
@testable import Benah

final class JamiyaRemindersTests: XCTestCase {
    /// Bahrain time: 1 January 2027 is round 1.
    private func bh(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }
    private func user(_ id: String = "omar") -> AppUser { AppUser(id: id, firstName: id.capitalized, surname: "X", phone: "39000000") }

    /// Turns: ali 1, sara 2, omar 3, huda 4 (the host).
    private func jamiya(round: Int = 1, payments: [JamiyaPayment] = [], id: String = "j") -> Jamiya {
        var j = Jamiya(id: id, name: "Familia", hostId: "huda", memberIds: ["ali", "sara", "omar", "huda"], memberCount: 4,
                       monthlyContribution: Money(dinars: 250), joinCode: "J-TEST1", startDate: bh(1, 1, 0))
        j.status = .active
        j.turns = ["ali": 1, "sara": 2, "omar": 3, "huda": 4]
        j.currentRound = round
        j.ledgerStart = 1
        j.payments = Dictionary(uniqueKeysWithValues: payments.map { ($0.id, $0) })
        return j
    }
    private func payment(_ status: JamiyaPayment.Status, _ kind: JamiyaPayment.Kind = .share) -> JamiyaPayment {
        JamiyaPayment(id: "p", kind: kind, round: 1, memberId: "omar", payerId: "omar", receiverId: "ali", method: .cash,
                      status: status, sentAt: bh(1, 1))
    }
    private func plan(_ j: Jamiya, _ who: AppUser? = nil, now: Date) -> [JamiyaReminder] {
        JamiyaReminderPlan.reminders(for: [j], user: who ?? user(), now: now)
    }
    private func names(_ reminders: [JamiyaReminder], round: Int) -> [String] {
        reminders.filter { $0.round == round }.map { $0.id.components(separatedBy: "-round-\(round)-")[1] }
    }

    func testBeforeOnAndAfterTheDayForEveryRoundIPay() {
        let all = plan(jamiya(), now: bh(1, 1, 8)).filter { $0.creditorId == nil }
        XCTAssertEqual(names(all, round: 1), ["today", "late"], "the day before has passed")
        XCTAssertEqual(names(all, round: 2), ["before", "today", "late"])
        XCTAssertEqual(names(all, round: 3), [], "I receive round 3")
        XCTAssertEqual(all.filter { $0.round == 2 }.map(\.date), [bh(1, 31, 18), bh(2, 1, 9), bh(2, 2, 9)])
    }

    func testPayingCancelsThisRoundOnly() {
        for status in [JamiyaPayment.Status.sent, .confirmed] {
            let all = plan(jamiya(payments: [payment(status)]), now: bh(1, 1, 8))
            XCTAssertEqual(names(all, round: 1), [], "\(status)")
            XCTAssertEqual(names(all, round: 2), ["before", "today", "late"])
        }
        XCTAssertEqual(names(plan(jamiya(payments: [payment(.rejected)]), now: bh(1, 1, 8)).filter { $0.creditorId == nil }, round: 1),
                       ["today", "late"], "not received: I still have to pay")
    }

    func testMovingTheDateMovesTheReminders() {
        var j = jamiya()
        j.startDate = bh(1, 10, 0)
        let first = plan(j, now: bh(1, 5)).first
        XCTAssertEqual(first?.date, bh(1, 9, 18))
        XCTAssertEqual(first?.id, plan(jamiya(), now: bh(1, 1, 0).addingTimeInterval(-86_400)).first?.id, "same id, so it replaces the old one")
    }

    func testAFullJamiyaThatHasNotStartedYet() {
        var j = jamiya(round: 0)
        j.status = .waiting
        XCTAssertEqual(plan(j, now: bh(1, 1, 0).addingTimeInterval(-86_400)).first?.id, "jamiya-j-round-1-before")
        j.memberIds = ["ali", "sara", "omar"]
        XCTAssertEqual(plan(j, now: bh(1, 1, 0).addingTimeInterval(-86_400)), [], "not full: it may not start")
    }

    func testWeeklyWhileIOwe() {
        let debts = plan(jamiya(), now: bh(1, 5)).filter { $0.creditorId != nil }
        XCTAssertEqual(debts.count, JamiyaReminderPlan.debtWeeks)
        XCTAssertEqual(debts.first?.creditorId, "ali")
        XCTAssertEqual(debts.first?.date, bh(1, 7, 10), "the next week starts on Thursday")
        XCTAssertEqual(debts[1].date, bh(1, 14, 10))

        // This week's reminder is already in the bell: not repeated on the phone.
        var told = jamiya()
        told.debtNoticeWeek = JamiyaService.week(now: bh(1, 7, 8))
        XCTAssertEqual(plan(told, now: bh(1, 7, 8)).first { $0.creditorId != nil }?.date, bh(1, 14, 10))

        for settled in [payment(.confirmed, .repayment), payment(.sent, .repayment), payment(.confirmed, .forgiven)] {
            XCTAssertFalse(plan(jamiya(payments: [settled]), now: bh(1, 5)).contains { $0.creditorId != nil && $0.round == 1 })
        }
        // After the last round the debt is still reminded, and nothing else is.
        var done = jamiya() // by round 4 all of these debts would cancel out
        done.status = .completed
        XCTAssertTrue(plan(done, now: bh(5, 1)).allSatisfy { $0.creditorId != nil })
        XCTAssertFalse(plan(done, now: bh(5, 1)).isEmpty)
    }

    func testMuteLeavingAndPreferences() {
        var muted = user(); muted.mutedGroupIds = ["j"]
        var off = user(); off.disabledNotificationTopics = [NotificationTopic.jamiyaReminders.rawValue]
        var noAlerts = user(); noAlerts.notificationsEnabled = false
        var noJamiya = user(); noJamiya.disabledNotificationTopics = [NotificationTopic.jamiyaUpdates.rawValue]
        for person in [muted, off, noJamiya, noAlerts, user("left")] { XCTAssertEqual(plan(jamiya(), person, now: bh(1, 1, 8)), []) }
    }

    func testStaysWithinTheLimit() {
        let many = (1...30).map { jamiya(id: "j\($0)") }
        let all = JamiyaReminderPlan.reminders(for: many, user: user(), now: bh(1, 1, 8))
        XCTAssertEqual(all.count, JamiyaReminderPlan.limit)
        XCTAssertEqual(all.map(\.date), all.map(\.date).sorted(), "the soonest are kept")
    }

    func testReminderTextHasNoAmount() {
        for reminder in plan(jamiya(), now: bh(1, 1, 0).addingTimeInterval(-86_400)) {
            let text = reminder.text(creditor: "Ali")
            XCTAssertEqual(DeviceNotificationContent.safe(text.title + text.body), text.title + text.body)
            XCTAssertTrue(JamiyaReminder.isReminder(reminder.id))
        }
        XCTAssertFalse(JamiyaReminder.isReminder("jamiya-j-start-check"))
    }

    // MARK: Words

    func testSwapWords() {
        let j = jamiya()
        XCTAssertEqual(j.swapChange(from: 2, to: 3), "You'll get round 3 (Mar 2027) instead of round 2 (Feb 2027).")
        XCTAssertTrue(j.swapChange(from: 2, to: 3, chooses: "Sara").hasPrefix("If Sara picks you, you'll get round 3"))
        XCTAssertEqual(JamiyaService.swapNotice("Abbas Ali", "Noor Ahmed", rounds: [3, 2]), "Abbas and Noor swapped rounds 2 and 3")
        XCTAssertEqual(JamiyaService.swapNotice("Ali Hasan", "Ali Omar", rounds: [2, 3]), "Ali Hasan and Ali Omar swapped rounds 2 and 3")
    }

    func testCardAndHomeWords() {
        var j = jamiya()
        j.startDate = BenahTime.today
        XCTAssertEqual(j.cardDetail(for: "ali"), "Round 1 of 4 · Your turn", "the round is named once")
        XCTAssertEqual(j.cardDetail(for: "sara"), "Round 1 of 4 · You still need to pay")
        XCTAssertEqual(HomeActivity(jamiya: j, me: "sara").badge, j.cardStatus(for: "sara").text)
        XCTAssertTrue(HomeActivity(jamiya: j, me: "sara").badge.hasPrefix("Pay BHD "))
    }
}
