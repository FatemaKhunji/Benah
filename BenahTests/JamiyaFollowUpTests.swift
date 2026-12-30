// JamiyaFollowUpTests.swift
// Remind once an hour, turns that are over, and rounds that move on without opening the Jam'iya.

import XCTest
@testable import Benah

final class JamiyaFollowUpTests: XCTestCase {
    /// Bahrain time: 1 January 2027 is round 1.
    private func bh(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }

    /// Turns: ali 1, sara 2, omar 3, huda 4 (the host).
    private func jamiya(round: Int = 1, payments: [JamiyaPayment] = []) -> Jamiya {
        var j = Jamiya(id: "j", name: "Familia", hostId: "huda", memberIds: ["ali", "sara", "omar", "huda"], memberCount: 4,
                       monthlyContribution: Money(dinars: 250), joinCode: "J-TEST1", startDate: bh(1, 1, 0))
        j.status = .active
        j.turns = ["ali": 1, "sara": 2, "omar": 3, "huda": 4]
        j.currentRound = round
        j.ledgerStart = 1
        j.payments = Dictionary(uniqueKeysWithValues: payments.map { ($0.id, $0) })
        return j
    }

    private func paid(_ member: String, to receiver: String, round: Int = 1,
                      _ status: JamiyaPayment.Status = .confirmed, sent: Date? = nil) -> JamiyaPayment {
        JamiyaPayment(id: "\(member)-\(round)", kind: .share, round: round, memberId: member, payerId: member, receiverId: receiver,
                      method: .cash, status: status, sentAt: sent ?? bh(1, 1))
    }

    // MARK: Remind once an hour

    func testEachMemberIsRemindedOnceAnHour() {
        var times = JamiyaRemindTimes()
        let now = bh(1, 2)
        XCTAssertEqual(times.claim(["ali", "sara"], in: "j", now: now), ["ali", "sara"])
        XCTAssertEqual(times.claim(["ali", "sara"], in: "j", now: now), [], "a second fast tap sends nothing")
        XCTAssertEqual(times.next("ali", in: "j", now: now.addingTimeInterval(60)), now.addingTimeInterval(3600))
        XCTAssertEqual(times.claim(["ali", "omar"], in: "j", now: now.addingTimeInterval(1800)), ["omar"], "only those not reminded yet")
        XCTAssertEqual(times.claim(["ali"], in: "other", now: now), ["ali"], "each Jam'iya on its own")
        XCTAssertNil(times.next("ali", in: "j", now: now.addingTimeInterval(3600)), "an hour later")
        XCTAssertEqual(Set(times.current(now: now.addingTimeInterval(3600)).times.keys), ["j/omar"])
    }

    func testAFailedReminderOrAClockMovedBackDoesNotBlock() {
        var times = JamiyaRemindTimes()
        _ = times.claim(["ali", "sara"], in: "j", now: bh(1, 2))
        times.release("ali", in: "j")
        XCTAssertNil(times.next("ali", in: "j", now: bh(1, 2)))
        XCTAssertNil(times.next("sara", in: "j", now: bh(1, 1)))
    }

    @MainActor func testTimesAreKeptOnThePhoneForEachPerson() throws {
        let name = "JamiyaFollowUpTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(JamiyaRemindLimit(defaults: defaults).claim(["ali"], in: "j", by: "huda"), ["ali"])
        let reopened = JamiyaRemindLimit(defaults: defaults)
        XCTAssertNotNil(reopened.next("ali", in: "j", by: "huda"))
        XCTAssertNil(reopened.next("ali", in: "j", by: "sara"), "someone else on this phone")
    }

    // MARK: Turns that are over

    func testATurnThatIsOverIsNotShownAsComing() {
        let all = ["sara", "omar", "huda"].map { paid($0, to: "ali") }
        XCTAssertTrue(jamiya(round: 2, payments: all).cardDetail(for: "ali").hasSuffix("You still need to pay"), "round 2 comes first")
        let mine = paid("ali", to: "sara", round: 2)
        XCTAssertTrue(jamiya(round: 2, payments: all + [mine]).cardDetail(for: "ali").hasSuffix("You received round 1"))
        XCTAssertTrue(jamiya(round: 2, payments: Array(all.dropLast()) + [mine]).cardDetail(for: "ali").hasSuffix("Your turn was round 1"),
                      "someone's payment hasn't arrived")
    }

    // MARK: Moving on without opening it

    func testOnlyJamiyasThatAreDueMoveOn() {
        let all = ["sara", "omar", "huda"].map { paid($0, to: "ali") }
        var j = jamiya(payments: all)
        XCTAssertTrue(JamiyaReminders.due([j], me: "ali", now: bh(1, 20)).isEmpty, "nothing to do in the middle of a round")
        XCTAssertFalse(j.isDueToMoveOn(now: bh(1, 31, 23)))
        XCTAssertTrue(j.isDueToMoveOn(now: bh(2, 1, 0)))
        XCTAssertEqual(JamiyaReminders.due([j], me: "ali", now: bh(2, 1, 0)).count, 1)
        j.invitedIds = ["ali"]
        XCTAssertTrue(JamiyaReminders.due([j], me: "ali", now: bh(2, 1, 0)).isEmpty, "not for someone only invited")
        j.status = .waiting
        XCTAssertFalse(j.isDueToMoveOn(now: bh(2, 1, 0)))

        // Huda paid her rounds: otherwise what she owes cancels round 4, and it's over right away.
        let last = jamiya(round: 4, payments: [paid("huda", to: "ali"), paid("huda", to: "sara", round: 2), paid("huda", to: "omar", round: 3)])
        XCTAssertFalse(last.isDueToMoveOn(now: bh(4, 4, 23)))
        XCTAssertTrue(last.isDueToMoveOn(now: bh(4, 5, 0)), "the last round's 3 days are over")
    }

    func testANoticeIsDueOnceAndNeverGoesBack() {
        var j = jamiya()
        XCTAssertFalse(j.hasNoticesToSend(now: bh(1, 1)))
        XCTAssertTrue(j.hasNoticesToSend(now: bh(1, 3)))
        // What sendAutomaticNotices saves.
        j.noticeKey = "1.late.2"
        j.lateNoticeRound = 1
        j.remindedRound = 1
        XCTAssertFalse(j.hasNoticesToSend(now: bh(1, 3)), "already sent")
        XCTAssertNil(j.newPaymentNoticeKey(now: bh(1, 2)), "a phone whose clock is behind doesn't send the older one")
        XCTAssertEqual(j.newPaymentNoticeKey(now: bh(1, 4)), "1.late.1")
        XCTAssertEqual(j.newPaymentNoticeKey(now: bh(1, 5)), "1.owed")
        j.noticeKey = "1.owed"
        j.debtNoticeWeek = JamiyaService.week(now: bh(1, 5))
        XCTAssertFalse(j.hasNoticesToSend(now: bh(1, 5)))
        XCTAssertTrue(j.hasNoticesToSend(now: bh(1, 13)), "the weekly debt reminder")
        j.currentRound = 2
        XCTAssertEqual(j.newPaymentNoticeKey(now: bh(2, 2)), "2.late.3")
    }
}
