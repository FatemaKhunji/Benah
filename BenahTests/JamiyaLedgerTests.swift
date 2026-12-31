// JamiyaLedgerTests.swift
// Who paid, who is late, who owes whom (Jamiya.ledger). No Firebase needed.

import XCTest
@testable import Benah

final class JamiyaLedgerTests: XCTestCase {
    /// Bahrain time: 1 January 2027 is round 1, due that day; late 2–4 January; a debt from 5 January.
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

    private func payment(_ kind: JamiyaPayment.Kind, _ member: String, by payer: String? = nil, to receiver: String,
                         round: Int = 1, _ status: JamiyaPayment.Status = .confirmed, sent: Date? = nil) -> JamiyaPayment {
        JamiyaPayment(id: "\(kind)-\(member)-\(payer ?? "")-\(receiver)-\(round)-\(status)", kind: kind, round: round, memberId: member,
                      payerId: payer ?? member, receiverId: receiver, method: .cash, status: status, sentAt: sent ?? bh(1, 1))
    }

    private func state(_ j: Jamiya, _ member: String, _ round: Int = 1, now: Date) -> JamiyaShare.State? {
        j.ledger(now: now).share(round: round, member: member)?.state
    }

    func testTheReceiverPaysNothing() {
        let shares = jamiya().ledger(now: bh(1, 1)).shares
        XCTAssertEqual(Set(shares.map(\.memberId)), ["sara", "omar", "huda"])
        XCTAssertFalse(jamiya().needsToPay("ali", now: bh(1, 1)))
    }

    func testUnpaidThenLateThenADebtExactlyAtMidnight() {
        let j = jamiya()
        XCTAssertEqual(state(j, "sara", now: bh(1, 1, 23)), .unpaid)
        XCTAssertEqual(state(j, "sara", now: bh(1, 2, 0).addingTimeInterval(1)), .late(daysLeft: 3))
        XCTAssertEqual(state(j, "sara", now: bh(1, 4, 23)), .late(daysLeft: 1))
        XCTAssertEqual(state(j, "sara", now: bh(1, 5, 0)), .owed)
        XCTAssertEqual(j.ledger(now: bh(1, 5)).debts(owedTo: "ali").count, 3)
    }

    func testAPaymentCountsOnlyOnceConfirmed() {
        let sent = payment(.share, "sara", to: "ali", .sent)
        XCTAssertEqual(state(jamiya(payments: [sent]), "sara", now: bh(1, 3)), .waiting(sent), "waiting isn't late")
        XCTAssertFalse(jamiya(payments: [sent]).isLate("sara", now: bh(1, 3)))
        XCTAssertEqual(state(jamiya(payments: [payment(.share, "sara", to: "ali")]), "sara", now: bh(1, 9)), .paid)
        let rejected = jamiya(payments: [payment(.share, "sara", to: "ali", .rejected)])
        XCTAssertEqual(state(rejected, "sara", now: bh(1, 1)), .unpaid)
        XCTAssertNotNil(rejected.ledger(now: bh(1, 1)).share(round: 1, member: "sara")?.rejected)
    }

    func testOnlyWhoeverIsOwedCanSayTheyGotCash() {
        func can(_ j: Jamiya, _ user: String, _ now: Date) -> Bool {
            j.canReceiveCash(j.ledger(now: now).share(round: 1, member: "sara")!, by: user)
        }
        for day in [1, 3, 9] { // unpaid, late, a debt
            XCTAssertTrue(can(jamiya(), "ali", bh(1, day)))
            for person in ["sara", "omar", "huda"] { XCTAssertFalse(can(jamiya(), person, bh(1, day)), person) }
        }
        XCTAssertFalse(can(jamiya(payments: [payment(.share, "sara", to: "ali", .sent)]), "ali", bh(1, 1)), "answer that one instead")
        XCTAssertFalse(can(jamiya(payments: [payment(.share, "sara", to: "ali")]), "ali", bh(1, 9)), "already paid")
        let covered = jamiya(payments: [payment(.cover, "sara", by: "omar", to: "ali")])
        XCTAssertTrue(can(covered, "omar", bh(1, 9)), "Sara owes Omar now")
        XCTAssertFalse(can(covered, "ali", bh(1, 9)))
    }

    func testUnpaidMembersComeFirst() {
        let j = jamiya(payments: [payment(.share, "sara", to: "ali"), payment(.share, "omar", to: "ali", .sent)])
        XCTAssertEqual(j.ledger(now: bh(1, 1)).shares(inRound: 1).unpaidFirst.map(\.memberId), ["huda", "omar", "sara"])
        XCTAssertEqual(jamiya().ledger(now: bh(1, 1)).shares(inRound: 1).unpaidFirst.map(\.memberId), ["sara", "omar", "huda"], "the same order")
        let covered = jamiya(payments: [payment(.cover, "sara", by: "omar", to: "ali")])
        XCTAssertEqual(covered.ledger(now: bh(1, 9)).shares(inRound: 1).unpaidFirst.last?.memberId, "sara", "Ali has that money")
    }

    func testCoveringMovesTheDebtToWhoeverCovered() {
        let covered = jamiya(payments: [payment(.cover, "sara", by: "omar", to: "ali", sent: bh(1, 3))])
        let share = covered.ledger(now: bh(1, 3)).share(round: 1, member: "sara")
        XCTAssertEqual(share?.creditorId, "omar")
        XCTAssertEqual(share?.isSettledForReceiver, true, "Ali got the money")
        XCTAssertEqual(share?.isOpenDebt, true, "Sara owes Omar")
        XCTAssertEqual(share?.canBeCovered, false)
        // Paying Ali afterwards doesn't settle it; paying Omar does.
        let repaid = jamiya(payments: [payment(.cover, "sara", by: "omar", to: "ali"), payment(.repayment, "sara", to: "omar")])
        XCTAssertEqual(state(repaid, "sara", now: bh(1, 9)), .paid)
        // A cover Ali said he didn't receive changes nothing.
        let refused = jamiya(payments: [payment(.cover, "sara", by: "omar", to: "ali", .rejected)])
        XCTAssertEqual(refused.ledger(now: bh(1, 9)).share(round: 1, member: "sara")?.creditorId, "ali")
    }

    /// Late or a debt: anyone but the late member and that round's receiver.
    func testWhoCanCover() {
        func coverers(_ j: Jamiya, _ member: String, now: Date) -> Set<String> {
            let share = j.ledger(now: now).share(round: 1, member: member)!
            return Set(j.memberIds.filter { share.canBeCovered(by: $0) })
        }
        XCTAssertEqual(coverers(jamiya(), "sara", now: bh(1, 1)), [], "not late yet")
        XCTAssertEqual(coverers(jamiya(), "sara", now: bh(1, 3)), ["omar", "huda"], "late")
        XCTAssertEqual(coverers(jamiya(), "sara", now: bh(1, 9)), ["omar", "huda"], "a debt")
        XCTAssertEqual(coverers(jamiya(round: 2), "omar", now: bh(2, 1)), ["sara", "huda"], "from an earlier round")
        for status in [JamiyaPayment.Status.sent, .confirmed] {
            XCTAssertEqual(coverers(jamiya(payments: [payment(.share, "sara", to: "ali", status)]), "sara", now: bh(1, 9)), [])
            XCTAssertEqual(coverers(jamiya(payments: [payment(.cover, "sara", by: "omar", to: "ali", status)]), "sara", now: bh(1, 9)), [])
        }
        XCTAssertEqual(jamiya().ledger(now: bh(1, 9)).share(round: 1, member: "sara")?.canBeCovered(by: nil), false)
    }

    func testOnlyThePersonOwedCanForgive() {
        XCTAssertEqual(state(jamiya(payments: [payment(.forgiven, "sara", to: "ali")]), "sara", now: bh(1, 9)), .forgiven)
        XCTAssertEqual(state(jamiya(payments: [payment(.forgiven, "sara", to: "omar")]), "sara", now: bh(1, 9)), .owed)
    }

    /// Sara missed Ali's round 1. In round 2 Ali owes Sara: neither pays.
    func testOppositeDebtsCancelOut() {
        let j = jamiya(round: 2)
        XCTAssertEqual(state(j, "sara", 1, now: bh(2, 1)), .cancelled(round: 2))
        XCTAssertEqual(state(j, "ali", 2, now: bh(2, 1)), .cancelled(round: 1))
        XCTAssertFalse(j.needsToPay("ali", now: bh(2, 1)))
        XCTAssertEqual(state(j, "omar", 1, now: bh(2, 1)), .owed, "Omar still owes Ali")
        // Not while Sara's repayment is waiting for Ali's answer.
        let waiting = jamiya(round: 2, payments: [payment(.repayment, "sara", to: "ali", .sent, sent: bh(1, 30))])
        XCTAssertEqual(state(waiting, "ali", 2, now: bh(2, 1)), .unpaid)
    }

    func testCoveredDebtCancelsWithTheOneWhoCovered() {
        // Omar covered Sara in round 1. In round 2 (Sara's turn) Omar owes Sara.
        let j = jamiya(round: 2, payments: [payment(.cover, "sara", by: "omar", to: "ali")])
        XCTAssertEqual(state(j, "omar", 2, now: bh(2, 1)), .cancelled(round: 1))
        XCTAssertEqual(state(j, "sara", 1, now: bh(2, 1)), .cancelled(round: 2))
    }

    func testRoundsMoveOnByDateAndTheLastOneFinishes() {
        XCTAssertEqual(jamiya().roundDue(now: bh(1, 31)), 1)
        XCTAssertEqual(jamiya().roundDue(now: bh(2, 1, 0)), 2)
        XCTAssertEqual(jamiya().roundDue(now: bh(7, 1)), 4, "never past the last round")
        // Huda paid everyone in the earlier rounds, so nothing cancels out in hers.
        let last = jamiya(round: 4, payments: [payment(.share, "huda", to: "ali"), payment(.share, "huda", to: "sara", round: 2),
                                               payment(.share, "huda", to: "omar", round: 3)])
        XCTAssertFalse(last.isDueToFinish(now: bh(4, 3)))
        XCTAssertTrue(last.isDueToFinish(now: bh(4, 5)), "what's left is a debt now")
    }

    // MARK: A payment its receiver doesn't answer

    func testOnlyTheReceiverAnswersAndThePayerCanReportStraightAway() {
        let saras = payment(.share, "sara", to: "ali", .sent), hosts = payment(.share, "huda", to: "ali", .sent)
        let cover = payment(.cover, "sara", by: "omar", to: "ali", .sent)
        let j = jamiya(payments: [saras, hosts])
        for person in j.memberIds { XCTAssertEqual(j.canAnswer(saras, by: person), person == "ali", person) }
        // Sent on 1 January at noon.
        for (sent, payer) in [(saras, "sara"), (hosts, "huda"), (cover, "omar")] {
            for person in j.memberIds { XCTAssertEqual(j.canReport(sent, by: person), person == payer, person) }
        }
        XCTAssertFalse(j.canReport(payment(.share, "sara", to: "ali"), by: "sara"), "confirmed")
        XCTAssertTrue(j.canReport(payment(.share, "sara", to: "ali", .rejected), by: "ali"), "not received: as before")
        for now in [bh(1, 1, 13), bh(1, 4, 11)] {
            XCTAssertTrue(j.reportLine(for: saras, now: now) { $0.capitalized }.hasSuffix("not confirmed yet."), "never says days that haven't passed")
        }
        // After 3 days the text says how long it really was.
        for (now, days) in [(bh(1, 4, 13), 3), (bh(1, 5, 11), 3), (bh(1, 5, 13), 4), (bh(1, 31, 13), 30)] {
            XCTAssertTrue(j.reportLine(for: saras, now: now) { $0.capitalized }.hasSuffix("not answered for \(days) days."), "\(days)")
            XCTAssertEqual(j.waitingText(for: saras, me: "sara", receiver: "Ali", now: now), "Ali hasn't answered for \(days) days")
        }
        XCTAssertEqual(j.waitingText(for: saras, me: "sara", receiver: "Ali", now: bh(1, 4, 11)), "Ali hasn't confirmed it yet")
        XCTAssertTrue(ReportReason.choices(for: .jamiya).contains(ReportReason.paidNotConfirmed))
    }

    func testAnUnansweredShareIsNeverADebt() {
        let sent = payment(.share, "sara", to: "ali", .sent)
        let j = jamiya(payments: [sent])
        for now in [bh(1, 3), bh(1, 9), bh(1, 28)] {
            let share = j.ledger(now: now).share(round: 1, member: "sara")!
            XCTAssertEqual(share.state, .waiting(sent))
            XCTAssertFalse(share.isDebt)
            XCTAssertFalse(j.hasDebt("sara", now: now), "she can still swap turns")
            XCTAssertFalse(j.isLate("sara", now: now))
            XCTAssertTrue([j].moneyOwed(for: "sara", now: now).iOwe.isEmpty)
            XCTAssertFalse([j].moneyOwed(for: "ali", now: now).owedToMe.contains { $0.share.memberId == "sara" })
        }
        // In the next round it's still there: for Ali to check, for Sara as sent. It cancels nothing.
        var next = j
        next.currentRound = 2
        XCTAssertEqual(next.earlierRounds(for: "ali", now: bh(2, 1)).status, .toCheck(1))
        XCTAssertEqual(next.earlierRounds(for: "sara", now: bh(2, 1)).items.first { $0.share.memberId == "sara" }?.kind, .sent(sent))
        XCTAssertEqual(next.unansweredCount(inRound: 1, now: bh(2, 1)), 1)
        XCTAssertEqual(state(next, "ali", 2, now: bh(2, 1)), .unpaid)
        // "Not received", even much later: a debt as usual, to pay again.
        let refused = jamiya(payments: [payment(.share, "sara", to: "ali", .rejected)])
        XCTAssertEqual(state(refused, "sara", now: bh(1, 9)), .owed)
    }

    func testAnUnansweredRepaymentOrCoverStaysSent() {
        let repayment = payment(.repayment, "sara", to: "ali", .sent, sent: bh(1, 6))
        let j = jamiya(payments: [repayment])
        XCTAssertEqual(state(j, "sara", now: bh(1, 28)), .waiting(repayment))
        XCTAssertTrue(j.hasDebt("sara", now: bh(1, 28)), "it already was a debt")
        XCTAssertFalse(j.ledger(now: bh(1, 28)).debts(of: "sara").contains(where: \.needsPayment), "no debt reminders")
        let cover = payment(.cover, "sara", by: "omar", to: "ali", .sent, sent: bh(1, 3))
        let covering = jamiya(payments: [cover, payment(.share, "omar", to: "ali")])
        XCTAssertEqual(state(covering, "sara", now: bh(1, 28)), .waiting(cover))
        XCTAssertFalse(covering.hasDebt("omar", now: bh(1, 28)), "Omar owes nothing for his cover")
    }

    func testTheLastRoundEndsWithAPaymentUnanswered() {
        // Omar pays Huda in the last round, and she never answers. Everyone else is settled.
        let earlier = [("ali", 1), ("sara", 2), ("omar", 3), ("huda", 4)].flatMap { receiver, round in
            ["ali", "sara", "omar", "huda"].filter { $0 != receiver && !($0 == "omar" && round == 4) }
                .map { payment(.share, $0, to: receiver, round: round) }
        }
        func last(_ status: JamiyaPayment.Status, by who: String? = nil) -> Jamiya {
            var p = payment(.share, "omar", to: "huda", round: 4, status, sent: bh(4, 1))
            p.answeredBy = who
            return jamiya(round: 4, payments: earlier + [p])
        }
        XCTAssertFalse(last(.sent).isDueToFinish(now: bh(4, 4)), "not before the 3 extra days are over")
        XCTAssertTrue(last(.sent).isDueToFinish(now: bh(4, 5)))
        XCTAssertTrue(last(.confirmed, by: "admin").isDueToFinish(now: bh(4, 2)), "an admin's answer can finish it")
        func done(_ status: JamiyaPayment.Status) -> Jamiya { var j = last(status); j.status = .completed; return j }
        for person in ["ali", "sara", "omar", "huda"] {
            XCTAssertEqual(done(.sent).finishedState(for: person, now: bh(5, 1)), .unanswered, person)
            XCTAssertEqual(done(.confirmed).finishedState(for: person, now: bh(5, 1)), .everyonePaid, person)
        }
        let waiting = done(.sent), sent = waiting.payments!.values.first { $0.status == .sent }!
        XCTAssertTrue(waiting.canAnswer(sent, by: "huda"))
        XCTAssertTrue(waiting.canReport(sent, by: "omar"))
        XCTAssertTrue(waiting.canDecide(sent, admin: "admin"))
        XCTAssertEqual(waiting.earlierRounds(for: "huda", now: bh(5, 1)).status, .toCheck(1))
        XCTAssertEqual(waiting.earlierRounds(for: "omar", now: bh(5, 1)).status, .sent)
        XCTAssertEqual(done(.rejected).finishedState(for: "omar", now: bh(5, 1)), .myMoneyOwed)
        XCTAssertEqual(try JamiyaService.receiver(of: "omar", round: 4, payer: "omar", in: done(.rejected)), "huda", "he can pay it again")
    }

    func testTheReceiverIsRemindedOnceADayForThreeDays() {
        let sent = payment(.share, "sara", to: "ali", .sent) // 1 January at noon
        var j = jamiya(payments: [sent, payment(.share, "omar", to: "ali")])
        XCTAssertEqual(j.answerRemindersDue(now: bh(1, 2, 11)), [:])
        XCTAssertEqual(j.answerRemindersDue(now: bh(1, 2, 13)), [sent.id: 1])
        j.answerReminders = [sent.id: 1]
        XCTAssertEqual(j.answerRemindersDue(now: bh(1, 3, 11)), [:], "once a day")
        XCTAssertEqual(j.answerRemindersDue(now: bh(1, 4, 13)), [sent.id: 3], "nobody opened it on day 2")
        j.answerReminders = [sent.id: 3]
        XCTAssertEqual(j.answerRemindersDue(now: bh(2, 9)), [:])
    }

    /// A Jam'iya saved when the host could still be asked to decide.
    func testAnOlderJamiyaStillLoads() throws {
        var hosts = payment(.share, "sara", to: "ali", .rejected)
        hosts.answeredBy = "huda"
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(jamiya(payments: [hosts]))) as? [String: Any])
        json["hostAskedIds"] = [hosts.id]
        let loaded = try JSONDecoder().decode(Jamiya.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(loaded.payments?[hosts.id]?.answeredBy, "huda")
        XCTAssertFalse(loaded.decidedByBenah(hosts), "it still says Huda answered")
        XCTAssertNil(loaded.answerReminders)
    }

    // MARK: Benah's team answers, from a report

    func testAnAdminAnswersOnceAndNeverInTheirOwnPayment() throws {
        let cover = payment(.cover, "sara", by: "omar", to: "ali", .sent)
        for (received, status) in [(true, JamiyaPayment.Status.confirmed), (false, .rejected)] {
            var j = jamiya(payments: [cover])
            try AdminService.deciding(cover.id, received: received, by: "admin", at: bh(1, 9), in: &j)
            let saved = try XCTUnwrap(j.payments?[cover.id])
            XCTAssertEqual(saved.status, status)
            XCTAssertEqual(saved.answeredBy, "admin")
            XCTAssertEqual(saved.answeredAt, bh(1, 9))
            XCTAssertEqual(j.paymentEdited, cover.id)
            XCTAssertTrue(j.decidedByBenah(saved))
            // Answered meanwhile: refused, and nothing changes.
            let before = j
            XCTAssertThrowsError(try AdminService.deciding(cover.id, received: !received, by: "admin", at: bh(1, 10), in: &j))
            XCTAssertEqual(j, before)
        }
        for person in ["huda", "omar", "ali", "sara"] {
            var j = jamiya(payments: [cover])
            XCTAssertThrowsError(try AdminService.deciding(cover.id, received: true, by: person, at: bh(1, 9), in: &j), person)
        }
        XCTAssertFalse(jamiya().decidedByBenah(payment(.forgiven, "sara", to: "ali")))
    }

    func testAnAdminChangesDidntReceiveToReceivedOnce() throws {
        var no = payment(.share, "sara", to: "ali", .rejected)
        no.answeredBy = "ali"
        var j = jamiya(payments: [no])
        XCTAssertEqual(state(j, "sara", now: bh(1, 9)), .owed)
        // Or the admin agrees with the receiver: it stays not received, and that's final too.
        var kept = j
        try AdminService.deciding(no.id, received: false, by: "admin", reporter: "sara", at: bh(1, 9), in: &kept)
        XCTAssertTrue(kept.decidedByBenah(kept.payments![no.id]!))
        XCTAssertEqual(state(kept, "sara", now: bh(1, 9)), .owed)
        XCTAssertTrue(kept.ledger(now: bh(1, 9)).share(round: 1, member: "sara")!.needsPayment, "she can record it again")
        XCTAssertThrowsError(try AdminService.deciding(no.id, received: true, by: "other", reporter: "sara", at: bh(1, 9), in: &kept))
        for person in ["huda", "sara", "ali"] { XCTAssertFalse(j.canMark(no, received: true, admin: person, reporter: "sara"), person) }
        try AdminService.deciding(no.id, received: true, by: "admin", reporter: "sara", at: bh(1, 9), in: &j)
        XCTAssertEqual(state(j, "sara", now: bh(1, 9)), .paid)
        XCTAssertThrowsError(try AdminService.deciding(no.id, received: false, by: "other", reporter: "ali", at: bh(1, 9), in: &j), "Benah decided")
        XCTAssertFalse(j.canReport(j.payments![no.id]!, by: "ali"))
    }

    func testNothingIsChangedOnceSomethingNewerWasRecorded() {
        var no = payment(.share, "sara", to: "ali", .rejected)
        no.answeredBy = "ali"
        for status in [JamiyaPayment.Status.sent, .confirmed, .rejected] {
            var again = payment(.repayment, "sara", to: "ali", status, sent: bh(1, 5))
            again.answeredBy = status == .sent ? nil : "ali"
            let j = jamiya(payments: [no, again])
            XCTAssertEqual(j.canMark(no, received: true, admin: "admin", reporter: "sara"), status == .rejected, "never paid twice")
        }
        // Omar covered Sara and she paid him back: his cover can't be undone.
        var cover = payment(.cover, "sara", by: "omar", to: "ali")
        cover.answeredBy = "ali"
        XCTAssertTrue(jamiya(payments: [cover]).canMark(cover, received: false, admin: "admin", reporter: "ali"))
        let back = payment(.repayment, "sara", to: "omar", sent: bh(1, 6))
        XCTAssertFalse(jamiya(payments: [cover, back]).canMark(cover, received: false, admin: "admin", reporter: "ali"))
    }

    func testAPaymentMarkedAsPaidByMistakeBecomesNotPaid() throws {
        var cash = payment(.share, "sara", to: "ali")
        cash.answeredBy = "ali"
        var j = jamiya(payments: [cash])
        for person in j.memberIds { XCTAssertEqual(j.canReport(cash, by: person), person == "ali", person) }
        XCTAssertFalse(j.canMark(cash, received: false, admin: "admin", reporter: "sara"), "only the receiver can say it was a mistake")
        XCTAssertFalse(j.canMark(cash, received: true, admin: "admin", reporter: "ali"))
        XCTAssertTrue(j.reportLine(for: cash) { $0.capitalized }.hasSuffix("marked as paid."))
        XCTAssertEqual(state(j, "sara", now: bh(1, 9)), .paid)
        try AdminService.deciding(cash.id, received: false, by: "admin", reporter: "ali", at: bh(1, 9), in: &j)
        XCTAssertEqual(state(j, "sara", now: bh(1, 9)), .owed)
        XCTAssertTrue(j.ledger(now: bh(1, 9)).share(round: 1, member: "sara")!.needsPayment, "she can pay again")
        // Still with Undo: not saved, so there is nothing to report.
        var undo = cash
        undo.id = JamiyaPayment.unsavedPrefix + "1"
        XCTAssertFalse(jamiya(payments: [undo]).canReport(undo, by: "ali"))
        XCTAssertFalse(jamiya().canReport(payment(.forgiven, "sara", to: "ali"), by: "ali"))
    }

    func testAPaymentsReasonsFitWhatHappened() {
        let sent = payment(.share, "sara", to: "ali", .sent), no = payment(.share, "sara", to: "ali", .rejected), paid = payment(.share, "sara", to: "ali")
        XCTAssertEqual(ReportReason.forPayment(sent, by: "sara").first, ReportReason.paidNotConfirmed)
        XCTAssertEqual(ReportReason.forPayment(no, by: "sara").first, ReportReason.saidNotReceived)
        XCTAssertEqual(ReportReason.forPayment(no, by: "ali").first, ReportReason.fakeProof)
        XCTAssertEqual(ReportReason.forPayment(paid, by: "ali").first, ReportReason.markedByMistake)
        XCTAssertEqual(ReportReason.person(in: no, for: ReportReason.saidNotReceived), "ali")
        XCTAssertEqual(ReportReason.person(in: no, for: ReportReason.fakeProof), "sara")
        XCTAssertNil(ReportReason.person(in: paid, for: ReportReason.markedByMistake))
        for reason in [ReportReason.saidNotReceived, ReportReason.markedByMistake] { XCTAssertTrue(ReportReason.isPayment(reason)) }
    }

    func testOnlyTheReportUnderThePaymentsOwnIdDecides() {
        let sent = payment(.share, "sara", to: "ali", .sent)
        let group = AdminGroup(source: .jamiya(jamiya(payments: [sent])))
        var report = Report(id: Report.id(forPayment: sent.id, by: "sara"), reporterId: "sara", reporterName: "Sara", module: .jamiya,
                            groupId: "j", groupName: "Familia", paymentId: sent.id, reason: ReportReason.paidNotConfirmed)
        func can(_ admin: String = "admin") -> Bool { ReportedPaymentSection.canDecide(report, in: group, admin: admin) }
        XCTAssertFalse(can(), "nobody took it")
        report.handlerId = "admin"
        XCTAssertTrue(can())
        XCTAssertFalse(can("other"))
        report.id = "second"
        XCTAssertFalse(can())
        report.id = Report.secondId(forPayment: sent.id, by: "sara")
        XCTAssertTrue(can(), "their second report about it")
        report.id = Report.id(forPayment: sent.id, by: "sara")
        report.status = .resolved
        XCTAssertFalse(can())
    }

    func testAJamiyaThatWasAlreadyRunningStartsRecordingInItsCurrentRound() {
        var j = jamiya(round: 3)
        j.ledgerStart = nil
        j.paidThisRound = ["ali": true]
        let ledger = j.ledger(now: bh(3, 1))
        XCTAssertEqual(Set(ledger.shares.map(\.round)), [3], "nobody owes anything from before")
        XCTAssertEqual(ledger.share(round: 3, member: "ali")?.state, .paid)
        j.status = .completed
        XCTAssertTrue(j.ledger(now: bh(9, 1)).shares.isEmpty)
    }

    func testLateAndDebtNoticesGoOutOncePerStep() {
        XCTAssertNil(jamiya().paymentNoticeKey(now: bh(1, 1)))
        XCTAssertEqual(jamiya().paymentNoticeKey(now: bh(1, 2)), "1.late.3")
        XCTAssertEqual(jamiya().paymentNoticeKey(now: bh(1, 4)), "1.late.1")
        XCTAssertEqual(jamiya().paymentNoticeKey(now: bh(1, 5)), "1.owed")
    }

    func testPaymentHistoryShowsMyRecordedPayments() {
        let j = jamiya(payments: [payment(.share, "sara", to: "ali", .sent), payment(.cover, "omar", by: "sara", to: "ali"),
                        payment(.forgiven, "sara", to: "ali"), payment(.share, "huda", to: "ali")])
        let records = PaymentHistoryViewModel.records(from: j, payer: "sara")
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(Set(records.map(\.status)), [.processing, .succeeded])
        XCTAssertTrue(records.allSatisfy { $0.amount == Money(dinars: 250) && $0.method == .cash })
    }

    // MARK: - Money owed across Jam'iyas

    /// Another Jam'iya with its own id, name and monthly amount.
    private func other(_ id: String, dinars: Int, round: Int = 1, payments: [JamiyaPayment] = []) -> Jamiya {
        var j = jamiya(round: round, payments: payments)
        j.id = id
        j.name = "Jam'iya \(id)"
        j.monthlyContribution = Money(dinars: dinars)
        return j
    }

    func testMoneyOwedAddsUpDebtsFromAllJamiyasBothWays() {
        // "j": Sara, Omar and Huda owe Ali 250 each. "k": Ali's round 2 debt to Sara, 40; the rest of round 1 is paid.
        let paid = ["sara", "omar", "huda"].map { payment(.share, $0, to: "ali") }
        let summary = [jamiya(), other("k", dinars: 40, round: 2, payments: paid)].moneyOwed(for: "ali", now: bh(2, 9))
        XCTAssertEqual(summary.owedToMe.map(\.jamiyaId), ["j", "j", "j"])
        XCTAssertEqual(Set(summary.owedToMe.map(\.share.memberId)), ["sara", "omar", "huda"])
        XCTAssertEqual(summary.totalOwedToMe, Money(dinars: 750))
        XCTAssertEqual(summary.iOwe.map(\.share.creditorId), ["sara"])
        XCTAssertEqual(summary.iOwe.map(\.jamiyaName), ["Jam'iya k"])
        XCTAssertEqual(summary.totalIOwe, Money(dinars: 40))
        XCTAssertEqual(summary.text, "You're owed BHD 750.000 · You owe BHD 40.000")
    }

    func testMoneyOwedTotalsUseEachJamiyasAmountNewestFirst() {
        // Huda owes Ali 250 (January), and Ali 40 and Sara 40 (January, February).
        let summary = [jamiya(), other("k", dinars: 40, round: 2)].moneyOwed(for: "huda", now: bh(2, 9))
        XCTAssertEqual(summary.totalIOwe, Money(dinars: 330))
        XCTAssertEqual(summary.iOwe.map(\.id), ["k-2-huda", "j-1-huda", "k-1-huda"])
        XCTAssertTrue(summary.owedToMe.isEmpty)
    }

    func testMoneyOwedLeavesOutSettledDebts() {
        let settled = [payment(.repayment, "sara", to: "ali"), payment(.forgiven, "omar", to: "ali")]
        let summary = [jamiya(payments: settled)].moneyOwed(for: "ali", now: bh(1, 9))
        XCTAssertEqual(summary.owedToMe.map(\.share.memberId), ["huda"])
        XCTAssertTrue([jamiya(payments: settled)].moneyOwed(for: "sara", now: bh(1, 9)).isEmpty)
        // Sara's round 1 and Ali's round 2 cancel out.
        let cancelled = [jamiya(round: 2)].moneyOwed(for: "ali", now: bh(2, 9))
        XCTAssertFalse(cancelled.owedToMe.contains { $0.share.memberId == "sara" })
        XCTAssertTrue(cancelled.iOwe.isEmpty)
    }

    func testMoneyOwedIncludesACompletedJamiya() {
        // Only Huda's repayment to Ali is missing.
        var one = jamiya(round: 4, payments: [
            payment(.share, "huda", to: "sara", round: 2), payment(.share, "huda", to: "omar", round: 3),
            payment(.share, "sara", to: "huda", round: 4), payment(.share, "omar", to: "huda", round: 4),
            payment(.share, "ali", to: "huda", round: 4),
        ])
        one.status = .completed
        XCTAssertEqual([one].moneyOwed(for: "huda", now: bh(6, 1)).iOwe.map(\.share.creditorId), ["ali"])
    }

    func testMoneyOwedTextForProfile() {
        XCTAssertEqual([jamiya()].moneyOwed(for: "sara", now: bh(1, 9)).text, "You owe BHD 250.000")
        XCTAssertEqual([jamiya()].moneyOwed(for: "ali", now: bh(1, 9)).text, "You're owed BHD 750.000")
        XCTAssertNil([jamiya()].moneyOwed(for: "ali", now: bh(1, 1)).text)
    }

    /// Home uses today's date, so these Jam'iyas started long ago.
    func testHomeShowsADebtFirstAndAlsoFromAFinishedJamiya() {
        var done = jamiya(round: 4, payments: [payment(.share, "huda", to: "sara", round: 2), payment(.share, "huda", to: "omar", round: 3),
                                               payment(.share, "ali", to: "huda", round: 4)])
        done.startDate = BenahTime.calendar.date(byAdding: .month, value: -6, to: .now)
        done.status = .completed
        let rows = HomeViewModel.finishedNeedingMe([done], me: "huda")
        XCTAssertEqual(rows.map(\.badge), ["Owe BHD 250"])
        XCTAssertTrue(HomeViewModel.finishedNeedingMe([done], me: "ali").isEmpty, "Ali owes nothing")

        // Three invitations are waiting too: the debt still comes first, inside the 3 rows Home shows.
        let invitations = (1...3).map { n in
            var row = HomeActivity(invitation: other("i\(n)", dinars: 10), hostName: "Ali")
            row.needsAction = true
            return row
        }
        XCTAssertEqual(HomeViewModel.moneyFirst(invitations + rows).first?.id, rows.first?.id)
        XCTAssertEqual(HomeViewModel.moneyFirst(invitations + rows).count, 4)
    }

    func testHomeShowsPaymentsToCheckThenPaymentsToMakeBeforeTheRest() {
        func started(_ name: String, _ payments: [JamiyaPayment]) -> Jamiya {
            var j = jamiya(payments: payments)
            j.id = name
            j.startDate = BenahTime.today
            return j
        }
        let toCheck = HomeActivity(jamiya: started("check", [payment(.share, "sara", to: "ali", .sent, sent: .now)]), me: "ali")
        let toPay = HomeActivity(jamiya: started("pay", []), me: "sara")
        XCTAssertEqual([toCheck.badge, toPay.badge], ["To check", "Pay BHD 250"])
        var owe = toPay
        owe.money = .owe
        let others = (1...3).map { HomeActivity(invitation: other("i\($0)", dinars: 10), hostName: "Ali") }
        XCTAssertEqual(HomeViewModel.moneyFirst(others + [toPay, toCheck, owe]).map(\.money), [.owe, .toCheck, .toPay, nil, nil, nil])
        XCTAssertEqual(HomeViewModel.moneyFirst(others + [toPay]).dropFirst().map(\.id), others.map(\.id), "the rest keeps its order")
    }

    func testAnOpenPaymentPageShowsThePaymentAsItIsNow() {
        let sent = payment(.share, "sara", to: "ali", .sent)
        var j = jamiya(payments: [sent])
        XCTAssertEqual(j.latest(sent).status, .sent)
        j.payments?[sent.id]?.status = .rejected
        XCTAssertEqual(j.latest(sent).status, .rejected)
        XCTAssertTrue(j.canReport(j.latest(sent), by: "sara"))
        j.payments = [:]
        XCTAssertEqual(j.latest(sent), sent, "still shown if it's gone")
    }

    func testHomeDoesNotSayStartsTodayAfterTheStartDate() {
        var waiting = jamiya()
        waiting.status = .waiting
        waiting.startDate = BenahTime.today
        XCTAssertTrue(HomeActivity(jamiya: waiting, me: "ali").subtitle.contains("Starts today"))
        waiting.startDate = BenahTime.calendar.date(byAdding: .day, value: -6, to: BenahTime.today)
        XCTAssertFalse(HomeActivity(jamiya: waiting, me: "ali").subtitle.contains("Starts"))
    }

    func testPaymentErrorsAreInPlainWords() {
        let refused = NSError(domain: "FIRFirestoreErrorDomain", code: 7,
                              userInfo: [NSLocalizedDescriptionKey: "Missing or insufficient permissions."])
        let offline = NSError(domain: "FIRFirestoreErrorDomain", code: 14)
        XCTAssertEqual(JamiyaPaymentProblem.text(for: refused, couldNot: "send this"),
                       "Couldn't send this. Benah didn't accept it, so nothing was saved. Try again later.")
        XCTAssertEqual(JamiyaPaymentProblem.text(for: offline, couldNot: "send this"),
                       "Couldn't send this. Check your connection and try again.")
        XCTAssertEqual(JamiyaPaymentProblem.text(for: JamiyaError.alreadyPaid, couldNot: "send this"),
                       "This has already been paid.")
    }

    // MARK: Late start

    /// Everyone but the host joined at `joined`. The start date is 1 January.
    private func full(joined: Date?, start: Date? = nil) -> Jamiya {
        var j = jamiya()
        j.status = .waiting
        j.startDate = start ?? bh(1, 1, 0)
        j.rulesAccepted = joined.map { date in Dictionary(uniqueKeysWithValues: j.memberIds.filter { $0 != j.hostId }.map { ($0, date) }) }
        return j
    }

    func testLastPersonJoiningAfterTheStartDayWaitsForANewDate() {
        let late = full(joined: bh(1, 3))
        XCTAssertTrue(late.needsNewStartDate(now: bh(1, 3)))
        XCTAssertFalse(late.isDueToStart(now: bh(1, 9)), "still waiting for the host days later")
        // The host picks 5 January: it waits for that day, then starts by itself.
        let moved = full(joined: bh(1, 3), start: bh(1, 5, 0))
        XCTAssertFalse(moved.needsNewStartDate(now: bh(1, 4)))
        XCTAssertFalse(moved.isDueToStart(now: bh(1, 4)))
        XCTAssertTrue(moved.isDueToStart(now: bh(1, 5, 0)))
        XCTAssertEqual(moved.paymentDayOfMonth, 5)
    }

    func testFullInTimeStillStartsByItself() {
        XCTAssertTrue(full(joined: bh(1, 1, 0).addingTimeInterval(-3600)).isDueToStart(now: bh(1, 1, 0)))
        XCTAssertTrue(full(joined: bh(1, 1, 0).addingTimeInterval(-3600)).isDueToStart(now: bh(1, 6)), "nobody opened the app for days")
        XCTAssertTrue(full(joined: bh(1, 1, 20)).isDueToStart(now: bh(1, 1, 20)),
                      "joining on the start day is in time")
    }

    func testUnknownJoinTimesStartOnTheDayButNotAfterIt() {
        XCTAssertTrue(full(joined: nil).isDueToStart(now: bh(1, 1)))
        XCTAssertTrue(full(joined: nil).needsNewStartDate(now: bh(1, 2)))
        XCTAssertFalse(full(joined: nil).isDueToStart(now: bh(1, 2)))
    }

    // MARK: Payments to check are on the page once

    func testAPaymentToCheckIsNeverShownTwice() {
        let now = bh(2, 2)
        let j = jamiya(round: 2, payments: [payment(.repayment, "huda", to: "ali", round: 1, .sent, sent: bh(2, 1)),
                                            payment(.share, "ali", to: "sara", round: 2, .sent, sent: bh(2, 1))])
        let ledger = j.ledger(now: now)
        for person in j.memberIds {
            let rows = ledger.shares(inRound: 2) + ledger.openDebts.filter { $0.round < 2 && ($0.memberId == person || $0.creditorId == person) }
            let inRows = rows.compactMap { $0.waitingPayment?.id }
            let extra = j.paymentsToAnswer(by: person, notIn: rows, now: now).map(\.id)
            XCTAssertTrue(Set(inRows).isDisjoint(with: extra), person)
            XCTAssertTrue(Set(j.paymentsToAnswer(by: person).map(\.id)).isSubset(of: inRows + extra), person)
        }
        // With no row for it, it's still there to check.
        XCTAssertEqual(j.paymentsToAnswer(by: "ali", notIn: [], now: now).count, 1)
    }

    // MARK: Earlier rounds

    /// Round 2 (Sara receives). From round 1, Omar and Huda still owe Ali; Sara's debt cancelled with Ali's.
    private func kinds(_ j: Jamiya, _ user: String, now: Date? = nil) -> [String: EarlierRounds.Kind] {
        let items = j.earlierRounds(for: user, now: now ?? bh(2, 1)).items
        return Dictionary(uniqueKeysWithValues: items.map { ($0.share.memberId, $0.kind) })
    }
    private func line(_ j: Jamiya, _ user: String, now: Date? = nil) -> EarlierRounds.Status? {
        j.earlierRounds(for: user, now: now ?? bh(2, 1)).status
    }

    func testEarlierRoundsShowsOnlyWhatICanDo() {
        let j = jamiya(round: 2)
        XCTAssertEqual(line(j, "sara"), .stillOwed(2))
        XCTAssertEqual(kinds(j, "sara"), ["omar": .canCover, "huda": .canCover])
        XCTAssertEqual(line(j, "omar"), .iOwe(["ali"]), "what I owe comes before what I can cover")
        XCTAssertEqual(kinds(j, "omar"), ["omar": .iOwe, "huda": .canCover])
        XCTAssertNil(line(j, "ali"), "what others owe me is in Money owed")
        XCTAssertEqual([j].moneyOwed(for: "ali", now: bh(2, 1)).owedToMe.count, 2)
        XCTAssertNil(line(jamiya(), "sara", now: bh(1, 9)), "this round isn't an earlier one")
        var done = j
        done.status = .completed
        XCTAssertNil(line(done, "sara"), "nothing to cover after the end")
        XCTAssertEqual(line(done, "omar", now: bh(2, 9)), .iOwe(["ali", "sara"]), "every round is over")
    }

    func testEarlierRoundsWithAPaymentWaiting() {
        let sent = payment(.repayment, "omar", to: "ali", .sent, sent: bh(1, 30))
        let settled = payment(.repayment, "huda", to: "ali")
        let j = jamiya(round: 2, payments: [sent, settled])
        XCTAssertEqual(line(j, "omar"), .sent)
        XCTAssertEqual(line(j, "ali"), .toCheck(1))
        XCTAssertNil(line(j, "sara"), "nothing to cover while it waits")
        XCTAssertNil(line(j, "huda", now: bh(2, 3)), "the host doesn't answer for Ali")
        XCTAssertEqual([j].moneyOwed(for: "ali", now: bh(2, 1)).owedToMe.count, 1, "also in Money owed")
        XCTAssertNil(line(jamiya(round: 2, payments: [settled, payment(.repayment, "omar", to: "ali")]), "sara"), "all settled: no row")
    }

    func testIOweSeveralPeopleFromEarlierRounds() {
        XCTAssertEqual(line(jamiya(round: 3), "huda", now: bh(3, 1)), .iOwe(["ali", "sara"]))
    }

    /// Sara covers Omar's round 1 debt to Ali, during round 2.
    func testCoveringADebtFromAnEarlierRound() throws {
        func to(_ payer: String, _ j: Jamiya) throws -> String {
            try JamiyaService.receiver(of: "omar", round: 1, payer: payer, in: j)
        }
        var open = jamiya(round: 2)
        open.startDate = BenahTime.calendar.date(byAdding: .month, value: -1, to: BenahTime.today) // the service uses today's date
        XCTAssertEqual(try to("sara", open), "ali")
        XCTAssertThrowsError(try to("ali", open), "the receiver can't cover")

        func with(_ status: JamiyaPayment.Status) -> Jamiya {
            var j = open
            let cover = payment(.cover, "omar", by: "sara", to: "ali", status)
            j.payments = [cover.id: cover]
            return j
        }
        // Waiting for Ali: a second cover and Omar's own repayment are both refused.
        for payer in ["huda", "omar"] {
            XCTAssertThrowsError(try to(payer, with(.sent))) { XCTAssertEqual($0 as? JamiyaError, .paymentWaiting) }
        }
        XCTAssertEqual(kinds(with(.sent), "ali", now: .now)["omar"], .toCheck(with(.sent).payments!.values.first!))
        XCTAssertEqual(line(with(.sent), "sara", now: .now), .sent)
        // Ali didn't receive it: as before, and it can be covered again.
        XCTAssertThrowsError(try to("huda", with(.rejected)), "her own payment first") { XCTAssertEqual($0 as? JamiyaError, .payOwnFirst) }
        var paidHerOwn = with(.rejected)
        let own = payment(.share, "huda", to: "sara", round: 2, .sent, sent: .now)
        paidHerOwn.payments?[own.id] = own
        XCTAssertEqual(try to("huda", paidHerOwn), "ali", "recorded is enough, even before Sara confirms it")
        XCTAssertEqual(try to("omar", with(.rejected)), "ali")
        // Confirmed: Omar owes Sara, which cancels with nothing of hers here except this round's.
        let share = with(.confirmed).ledger().share(round: 1, member: "omar")
        XCTAssertEqual(share?.creditorId, "sara")
        XCTAssertThrowsError(try to("huda", with(.confirmed)), "a covered debt isn't covered again")
    }

    func testAnEarlierCoverCancelsAnOppositeDebt() {
        // Round 3 (Omar receives): Sara owes Omar. She covered his round 1 debt, so neither pays.
        let j = jamiya(round: 3, payments: [payment(.cover, "omar", by: "sara", to: "ali", sent: bh(2, 20)),
                                            payment(.share, "omar", to: "sara", round: 2)])
        XCTAssertEqual(state(j, "omar", 1, now: bh(3, 1)), .cancelled(round: 3))
        XCTAssertEqual(state(j, "sara", 3, now: bh(3, 1)), .cancelled(round: 1))
    }

    // MARK: Completed page

    /// Four rounds of 4 × 250: 4,000 in all, when everything arrived.
    func testTotalPaidOutLeavesOutWhatNeverArrived() {
        func total(_ change: [JamiyaPayment], leavingOut: Set<String> = []) -> Money {
            let turns = ["ali": 1, "sara": 2, "omar": 3, "huda": 4]
            let all = turns.flatMap { receiver, round in
                turns.keys.filter { $0 != receiver && !leavingOut.contains("\($0)-\(round)") }
                    .map { payment(.share, $0, to: receiver, round: round) }
            }
            var j = jamiya(round: 4, payments: all + change)
            j.status = .completed
            return j.totalPaidOut(now: bh(9, 1))
        }
        let omars: Set = ["omar-1"]
        XCTAssertEqual(total([]), Money(dinars: 4000))
        XCTAssertEqual(total([], leavingOut: ["omar-1", "huda-2"]), Money(dinars: 3500), "two still owed")
        XCTAssertEqual(total([payment(.repayment, "omar", to: "ali", .sent)], leavingOut: omars), Money(dinars: 3750), "not confirmed")
        XCTAssertEqual(total([payment(.forgiven, "omar", to: "ali")], leavingOut: omars), Money(dinars: 3750), "forgiven: never paid")
        XCTAssertEqual(total([payment(.cover, "omar", by: "sara", to: "ali")], leavingOut: omars), Money(dinars: 4000),
                       "covered: Ali has it, though Omar still owes Sara")
        XCTAssertEqual(total([], leavingOut: ["sara-1", "ali-2"]), Money(dinars: 4000), "opposite debts: both sides settled")
    }

    // MARK: Why debts cancelled out

    func testOwedTheSameIsTrueForEveryCancelledDebt() {
        let covered = payment(.cover, "sara", by: "omar", to: "ali")
        for payments in [[], [covered], [payment(.share, "huda", to: "sara", round: 2)]] {
            for round in 1...4 {
                let ledger = jamiya(round: round, payments: payments).ledger(now: bh(round, 9))
                for share in ledger.shares {
                    guard case .cancelled(let other) = share.state else { continue }
                    let opposite = ledger.share(round: other, member: share.creditorId)
                    XCTAssertEqual(opposite?.creditorId, share.memberId, "the person owed here owed the member there")
                    XCTAssertEqual(opposite?.state, .cancelled(round: share.round), "one debt against one other")
                }
            }
        }
    }

    func testOwedTheSameWords() {
        let share = jamiya(round: 2).ledger(now: bh(2, 1)).share(round: 2, member: "ali")! // Ali owes Sara, who owed him
        let names = ["ali": "Ali Hasan", "sara": "Sara Ahmed"]
        XCTAssertEqual(share.owedTheSame(me: "huda") { names[$0]! }, "Sara owed Ali the same")
        XCTAssertEqual(share.owedTheSame(me: "ali") { names[$0]! }, "Sara owed you the same")
        XCTAssertEqual(share.owedTheSame(me: "sara") { names[$0]! }, "You owed Ali the same")
        let same = ["ali": "Fatima Ahmed", "sara": "Fatima Alrafaei"]
        XCTAssertEqual(share.owedTheSame(me: "huda") { same[$0]! }, "Fatima Alrafaei owed Fatima Ahmed the same")
    }

    // MARK: Before it starts, and cash with Undo

    func testTheDetailsLockOnceSomeoneElseIsInOrInvited() {
        var j = jamiya()
        j.status = .waiting
        XCTAssertFalse(j.canEditDetails)
        XCTAssertFalse(j.canMoveStartDate(now: bh(1, 1).addingTimeInterval(-86_400 * 2)))
        XCTAssertFalse(j.canMoveStartDate(now: bh(1, 1)), "everyone can still join today")
        XCTAssertTrue(j.canMoveStartDate(now: bh(1, 2)), "the day is over and it didn't start")
        j.memberIds = ["huda", "sara"]
        j.invitedIds = ["sara"]
        XCTAssertFalse(j.canEditDetails, "only invited")
        j.memberIds = ["huda"]
        j.invitedIds = []
        XCTAssertTrue(j.canEditDetails)
        j.status = .active
        XCTAssertFalse(j.canEditDetails)
    }

    @MainActor func testMarkedCashShowsAsPaidBeforeItIsSaved() {
        var j = jamiya()
        j.startDate = BenahTime.today
        let share = j.ledger().share(round: 1, member: "sara")!
        let item = JamiyaCash.Item(id: "x", jamiyaId: "j", share: share, receiverId: "ali")
        XCTAssertEqual(j.showing([item]).ledger().share(round: 1, member: "sara")?.state, .paid)
        XCTAssertNil(j.payments?["x"], "nothing is saved")
        // Sara recorded it herself meanwhile: hers is shown.
        let own = payment(.share, "sara", to: "ali", .sent, sent: .now)
        j.payments = [own.id: own]
        XCTAssertEqual(j.showing([item]).ledger().share(round: 1, member: "sara")?.state, .waiting(own))
    }

    @MainActor func testUndoNeverSavesTheCash() {
        let share = jamiya().ledger(now: bh(1, 1)).share(round: 1, member: "sara")!
        let id = JamiyaCash.shared.mark(share, in: "j", by: "ali") { XCTFail("saved"); return true }
        XCTAssertTrue(JamiyaCash.shared.undo(id))
        XCTAssertFalse(JamiyaCash.shared.undo(id), "only once")
        XCTAssertTrue(JamiyaCash.shared.items.isEmpty)
    }

    // MARK: A round that is over

    private func action(_ j: Jamiya, _ member: String, by user: String, round: Int = 1, now: Date? = nil) -> JamiyaShare.Action? {
        j.action(for: j.ledger(now: now ?? bh(2, 9)).share(round: round, member: member)!, by: user, opensPaid: true)
    }
    private func rowLine(_ j: Jamiya, _ member: String, me: String, round: Int = 1) -> ShareLine {
        ShareLine(j.ledger(now: bh(2, 9)).share(round: round, member: member)!, in: j, me: me, isPast: true) { $0.capitalized }
    }

    func testRoundRowsSayWhatHappened() {
        let paid = payment(.share, "omar", to: "ali", sent: bh(1, 2))
        XCTAssertEqual(rowLine(jamiya(round: 2, payments: [paid]), "omar", me: "sara"), rowLine(jamiya(round: 2, payments: [paid]), "omar", me: "ali"))
        XCTAssertEqual(rowLine(jamiya(round: 2, payments: [paid]), "omar", me: "ali").detail, "\(bh(1, 2).benahDayMonth) · Cash")
        XCTAssertEqual(rowLine(jamiya(round: 2, payments: [paid]), "omar", me: "ali").badge, "Paid")

        let open = rowLine(jamiya(round: 2), "omar", me: "sara")
        XCTAssertEqual([open.detail, open.badge, open.spoken], ["BHD 250.000", "Owes", "Owes Ali"])
        XCTAssertEqual(rowLine(jamiya(round: 2), "omar", me: "omar").badge, "You owe")
        XCTAssertEqual(rowLine(jamiya(round: 2), "sara", me: "omar").detail, "Ali owed Sara the same")

        let covered = rowLine(jamiya(round: 2, payments: [payment(.cover, "omar", by: "huda", to: "ali")]), "omar", me: "huda")
        XCTAssertEqual([covered.detail, covered.badge, covered.spoken], ["Covered by you", "Paid", nil], "Ali has the money")
        let forgiven = rowLine(jamiya(round: 2, payments: [payment(.forgiven, "omar", to: "ali")]), "omar", me: "ali")
        XCTAssertEqual([forgiven.detail, forgiven.badge], ["Forgiven", "Settled"])
        let sent = jamiya(round: 2, payments: [payment(.repayment, "omar", to: "ali", .sent, sent: .now)])
        XCTAssertEqual([rowLine(sent, "omar", me: "ali").badge, rowLine(sent, "omar", me: "ali").detail], ["To check", "BHD 250.000"])
        XCTAssertEqual(rowLine(sent, "omar", me: "omar").badge, "Sent")
        // Marked as paid before payments were recorded: no date or method.
        var old = jamiya(round: 2)
        old.paidThisRound = ["omar": true]
        XCTAssertEqual(rowLine(old, "omar", me: "ali").detail, "BHD 250.000")
        XCTAssertNil(action(old, "omar", by: "ali"))
    }

    /// 31 Dec, Sarah: the receiver couldn't open a paid row in the round that is running.
    func testWhoeverGotTheMoneyOpensAPaidRowToReportAMistake() {
        let now = bh(1, 9)
        func opens(_ j: Jamiya, _ member: String, by user: String) -> JamiyaShare.Action? {
            j.actionThisRound(for: j.ledger(now: now).share(round: 1, member: member)!, by: user)
        }
        // Cash the receiver marked, and a payment the member recorded: the same.
        for method in [JamiyaPayment.Method.cash, .benefitPay] {
            var paid = payment(.share, "omar", to: "ali")
            paid.method = method
            paid.answeredBy = "ali"
            let j = jamiya(payments: [paid])
            XCTAssertEqual(opens(j, "omar", by: "ali"), .payment(paid))
            XCTAssertTrue(j.canReport(paid, by: "ali"))
            for person in ["omar", "sara", "huda"] { XCTAssertNil(opens(j, "omar", by: person), person) }
        }
        // Covered: the receiver opens the cover, and whoever covered opens the money they got back.
        let back = payment(.repayment, "sara", to: "omar"), j = covered([back])
        XCTAssertEqual(opens(j, "sara", by: "ali"), .payment(j.ledger(now: now).share(round: 1, member: "sara")!.cover!))
        XCTAssertEqual(opens(j, "sara", by: "omar"), .payment(back))
        XCTAssertNil(opens(j, "sara", by: "sara"))
        // Marked in an older version: no payment to open, only for the receiver to be told so.
        var old = jamiya()
        old.paidThisRound = ["omar": true]
        let share = old.ledger(now: now).share(round: 1, member: "omar")!
        XCTAssertNil(old.actionThisRound(for: share, by: "ali"))
        XCTAssertTrue(old.isOldPaidMark(share, for: "ali"))
        XCTAssertFalse(old.isOldPaidMark(share, for: "sara"))
    }

    /// Opened while Undo was offered: the page follows the payment once it's saved, so it can be reported.
    func testAPageOpenedDuringUndoShowsTheSavedPayment() {
        var marked = payment(.share, "omar", to: "ali")
        marked.id = JamiyaPayment.unsavedPrefix + "1"
        marked.method = .cash
        marked.answeredBy = "ali"
        XCTAssertEqual(jamiya().latest(marked), marked)
        XCTAssertFalse(jamiya().canReport(marked, by: "ali"))
        var saved = marked
        saved.id = "real"
        saved.sentAt = marked.sentAt.addingTimeInterval(9)
        XCTAssertEqual(jamiya(payments: [saved]).latest(marked), saved)
        XCTAssertTrue(jamiya(payments: [saved]).canReport(saved, by: "ali"))
    }

    func testEachRoundRowOpensOneThing() {
        let j = jamiya(round: 2)
        XCTAssertEqual(action(j, "omar", by: "omar"), .debt)
        XCTAssertEqual(action(j, "omar", by: "ali"), .debt, "Remind and Forgive")
        XCTAssertNil(action(j, "omar", by: "sara"), "Cover is behind the row")
        let owed = j.ledger(now: bh(2, 9)).share(round: 1, member: "omar")!
        XCTAssertTrue(j.canCover(owed, by: "sara"))
        for person in ["ali", "omar"] { XCTAssertFalse(j.canCover(owed, by: person), person) }
        XCTAssertNil(action(j, "sara", by: "ali"), "cancelled out: nothing to do")
        var done = j
        done.status = .completed
        XCTAssertFalse(done.canCover(owed, by: "sara"), "no covering after the end")
        XCTAssertEqual(action(done, "omar", by: "omar"), .debt)

        // A paid one: only for those who may see the proof.
        let paid = payment(.share, "omar", to: "ali"), withPaid = jamiya(round: 2, payments: [paid])
        for person in ["omar", "ali", "huda"] { XCTAssertEqual(action(withPaid, "omar", by: person), .payment(paid), person) }
        XCTAssertNil(action(withPaid, "omar", by: "sara"))
        XCTAssertNil(withPaid.action(for: withPaid.ledger(now: bh(2, 9)).share(round: 1, member: "omar")!, by: "ali"), "not in Payments this round")
        let sent = payment(.repayment, "omar", to: "ali", .sent, sent: bh(2, 8)), waiting = jamiya(round: 2, payments: [sent])
        for person in ["omar", "ali", "huda"] { XCTAssertEqual(action(waiting, "omar", by: person), .payment(sent), person) }
        XCTAssertNil(action(waiting, "omar", by: "sara"))
    }

    func testWhichRoundsAreUnsettled() {
        let j = jamiya(round: 2, payments: [payment(.repayment, "omar", to: "ali", .sent)])
        XCTAssertTrue(j.isOver(round: 1))
        XCTAssertFalse(j.isOver(round: 2))
        XCTAssertEqual(j.unpaidCount(inRound: 1, now: bh(2, 1)), 2, "Huda, and Omar until Ali confirms")
        // The finished page lists my own debts above the rounds.
        XCTAssertEqual(j.unpaidCount(inRound: 1, notCounting: "huda", now: bh(2, 1)), 1, "Omar's")
        XCTAssertEqual(j.unpaidCount(inRound: 1, notCounting: "ali", now: bh(2, 1)), 0, "both are owed to Ali")
        XCTAssertEqual(j.unpaidCount(inRound: 1, notCounting: "sara", now: bh(2, 1)), 2)
        let settled = jamiya(round: 2, payments: [payment(.repayment, "omar", to: "ali"), payment(.forgiven, "huda", to: "ali")])
        XCTAssertEqual(settled.unpaidCount(inRound: 1, now: bh(2, 1)), 0)
        let covered = jamiya(round: 2, payments: [payment(.repayment, "omar", to: "ali"), payment(.cover, "huda", by: "omar", to: "ali")])
        XCTAssertEqual(covered.unpaidCount(inRound: 1, now: bh(2, 1)), 0, "covered: Ali has the money")
        var old = jamiya(round: 3)
        old.ledgerStart = 2
        XCTAssertFalse(old.hasRecord(ofRound: 1, now: bh(3, 1)))
        XCTAssertTrue(old.hasRecord(ofRound: 2, now: bh(3, 1)))
        // Two earlier rounds need Huda: each has its own status.
        let earlier = jamiya(round: 3).earlierRounds(for: "huda", now: bh(3, 1))
        XCTAssertEqual(earlier.rounds, [2, 1])
        XCTAssertEqual(earlier.status(ofRound: 1), .iOwe(["ali"]))
        XCTAssertEqual(earlier.status(ofRound: 2), .iOwe(["sara"]))
    }

    func testWhichFinishedPageShows() {
        /// Everything is paid except Omar's round 1, which has `change` instead.
        func state(_ change: [JamiyaPayment], for user: String) -> Jamiya.FinishedState {
            let turns = ["ali": 1, "sara": 2, "omar": 3, "huda": 4]
            let rest = turns.flatMap { receiver, round in
                turns.keys.filter { $0 != receiver && !($0 == "omar" && round == 1) }.map { payment(.share, $0, to: receiver, round: round) }
            }
            var j = jamiya(round: 4, payments: rest + change)
            j.status = .completed
            return j.finishedState(for: user, now: bh(9, 1))
        }
        for person in ["omar", "ali"] { XCTAssertEqual(state([], for: person), .myMoneyOwed, person) }
        for person in ["sara", "huda"] { XCTAssertEqual(state([], for: person), .owedBetweenOthers, person) }
        XCTAssertEqual(state([payment(.repayment, "omar", to: "ali", .sent)], for: "ali"), .myMoneyOwed, "not confirmed yet")
        let cover = payment(.cover, "omar", by: "sara", to: "ali")
        for person in ["omar", "sara"] { XCTAssertEqual(state([cover], for: person), .myMoneyOwed, person) }
        for person in ["ali", "huda"] { XCTAssertEqual(state([cover], for: person), .everyonePaid, person) }
        XCTAssertEqual(state([cover, payment(.forgiven, "omar", to: "sara")], for: "ali"), .everyonePaid, "Ali was paid")
        XCTAssertEqual(state([cover, payment(.repayment, "omar", to: "sara")], for: "sara"), .everyonePaid)
        XCTAssertEqual(state([payment(.repayment, "omar", to: "ali")], for: "omar"), .everyonePaid)
        XCTAssertEqual(state([payment(.forgiven, "omar", to: "ali")], for: "omar"), .allSettled)
    }

    // MARK: Covered: paid in the round, a debt between those two elsewhere

    /// Round 1 (Ali receives): Huda paid, Omar covered Sara. `more`: what happened after.
    private func covered(round: Int = 1, _ more: [JamiyaPayment] = []) -> Jamiya {
        jamiya(round: round, payments: [payment(.share, "huda", to: "ali"), payment(.share, "omar", to: "ali"),
                                        payment(.cover, "sara", by: "omar", to: "ali", sent: bh(1, 3))] + more)
    }

    func testACoveredPaymentIsPaidForEveryoneWhateverIsOwed() {
        let after: [[JamiyaPayment]] = [[], [payment(.repayment, "sara", to: "omar", .sent)], [payment(.repayment, "sara", to: "omar", .rejected)],
                                        [payment(.repayment, "sara", to: "omar")], [payment(.forgiven, "sara", to: "omar")]]
        for more in after {
            let j = covered(more), share = j.ledger(now: bh(1, 9)).share(round: 1, member: "sara")!
            for person in j.memberIds {
                for isPast in [false, true] {
                    let line = ShareLine(share, in: j, me: person, isPast: isPast) { $0.capitalized }
                    XCTAssertEqual(line, ShareLine(share, in: j, me: person == "omar" ? "omar" : nil, isPast: isPast) { $0.capitalized })
                    XCTAssertEqual([line.detail, line.badge], [person == "omar" ? "Covered by you" : "Covered by Omar", "Paid"])
                }
                XCTAssertNil(j.action(for: share, by: person), "nothing to open in Payments this round")
            }
            // In the round view: the cover's details, for those who may see its proof.
            XCTAssertEqual(j.action(for: share, by: "ali", opensPaid: true), .payment(share.cover!))
            XCTAssertNil(j.action(for: share, by: "sara", opensPaid: true))
            XCTAssertEqual(j.roundWord(now: bh(1, 9)), "paid")
            XCTAssertEqual(j.unpaidCount(inRound: 1, now: bh(1, 9)), 0)
            XCTAssertFalse(j.needsToPay("sara", now: bh(1, 9)))
        }
        // Not confirmed by Ali yet: not paid.
        let waiting = jamiya(payments: [payment(.cover, "sara", by: "omar", to: "ali", .sent, sent: bh(1, 3))])
        XCTAssertEqual(ShareLine(waiting.ledger(now: bh(1, 3)).share(round: 1, member: "sara")!, in: waiting, me: "ali", isPast: false) { $0 }.badge, "To check")
        XCTAssertEqual(jamiya(payments: [payment(.forgiven, "sara", to: "ali")]).roundWord(now: bh(1, 9)), "settled")
        XCTAssertEqual(jamiya(round: 2).roundWord(now: bh(2, 1)), "settled", "Ali's was cancelled out")
    }

    func testTheRowForRepayingWhoeverCovered() {
        let j = covered()
        func status(_ j: Jamiya, _ person: String, now: Date? = nil) -> CoverDebts.Status? { j.coverDebts(for: person, now: now ?? bh(1, 9)).status }
        XCTAssertEqual(status(j, "sara"), .iOwe(["omar"]))
        XCTAssertEqual(j.coverDebts(for: "sara", now: bh(1, 9)).onlyDebt?.creditorId, "omar")
        for person in ["omar", "ali", "huda"] { XCTAssertNil(status(j, person), person) }
        XCTAssertEqual([j].moneyOwed(for: "omar", now: bh(1, 9)).owedToMe.count, 1, "Omar sees it in Money owed")
        XCTAssertEqual([j].moneyOwed(for: "sara", now: bh(1, 9)).iOwe.count, 1)

        let sent = payment(.repayment, "sara", to: "omar", .sent, sent: bh(1, 9))
        XCTAssertEqual(status(covered([sent]), "sara"), .sent)
        XCTAssertEqual(status(covered([sent]), "omar"), .toCheck(sent))
        XCTAssertNil(status(covered([sent]), "huda", now: bh(1, 13)), "the host doesn't answer for Omar")
        // Never listed a second time.
        let rows = covered([sent]).ledger(now: bh(1, 13)).shares(inRound: 1)
        for person in ["omar", "huda"] {
            XCTAssertTrue(covered([sent]).paymentsToAnswer(by: person, notIn: rows, now: bh(1, 13)).isEmpty, person)
            XCTAssertTrue(covered([sent]).paymentsToAnswer(by: person, notIn: [], now: bh(1, 13)).isEmpty, person)
        }
        XCTAssertNil(status(covered([payment(.repayment, "sara", to: "omar")]), "sara"))
    }

    func testCoverDebtsFromEarlierRoundsAreOnlyInTheirOwnRow() {
        // Round 2 (Sara receives): Omar paid her, so his cover of her round 1 doesn't cancel out.
        let paid = payment(.share, "omar", to: "sara", round: 2, sent: bh(2, 1))
        let j = covered(round: 2, [paid])
        XCTAssertEqual(j.coverDebts(for: "sara", now: bh(2, 1)).status, .iOwe(["omar"]))
        for person in j.memberIds { XCTAssertNil(j.earlierRounds(for: person, now: bh(2, 1)).status, person) }
        let sent = payment(.repayment, "sara", to: "omar", .sent, sent: bh(2, 1))
        XCTAssertNil(covered(round: 2, [paid, sent]).earlierRounds(for: "omar", now: bh(2, 1)).status)
        XCTAssertEqual(covered(round: 2, [paid, sent]).coverDebts(for: "omar", now: bh(2, 1)).status, .toCheck(sent))
        // Covered in two rounds by two people: the row opens the list.
        let two = jamiya(round: 2, payments: [payment(.cover, "huda", by: "omar", to: "ali"), payment(.cover, "huda", by: "ali", to: "sara", round: 2)])
        XCTAssertEqual(two.coverDebts(for: "huda", now: bh(2, 9)).status, .iOwe(["ali", "omar"]))
        XCTAssertNil(two.coverDebts(for: "huda", now: bh(2, 9)).onlyDebt)
    }

    // MARK: A payment that wasn't received: its proof, for whoever sent it, the receiver and the host

    func testWhoOpensAPaymentThatWasNotReceived() {
        let refused = payment(.share, "sara", to: "ali", .rejected, sent: bh(1, 1))
        let j = jamiya(payments: [refused])
        func open(_ j: Jamiya, _ user: String, _ now: Date) -> JamiyaShare.Action? {
            j.action(for: j.ledger(now: now).share(round: 1, member: "sara")!, by: user)
        }
        func proof(_ j: Jamiya, _ user: String, _ now: Date) -> JamiyaPayment? {
            j.refusedPayment(of: j.ledger(now: now).share(round: 1, member: "sara")!, for: user)
        }
        // Before it's late: the row opens the payment itself.
        for person in ["huda", "sara", "ali"] { XCTAssertEqual(open(j, person, bh(1, 1)), .payment(refused), person) }
        XCTAssertEqual(proof(j, "ali", bh(1, 1)), refused)
        XCTAssertNil(open(j, "omar", bh(1, 1)))
        XCTAssertNil(proof(j, "omar", bh(1, 1)))
        // Late: still the payment. A debt: its sheet for Sara and Ali, with the payment in it.
        for person in ["huda", "sara", "ali"] { XCTAssertEqual(open(j, person, bh(1, 3)), .payment(refused), person) }
        XCTAssertEqual(open(j, "huda", bh(1, 9)), .payment(refused))
        XCTAssertEqual(open(j, "sara", bh(1, 9)), .debt)
        XCTAssertEqual(open(j, "ali", bh(1, 9)), .debt)
        for person in ["huda", "sara", "ali"] { XCTAssertEqual(proof(j, person, bh(1, 9)), refused, person) }
        // Only to look at: the host can't answer it.
        XCTAssertFalse(j.canAnswer(refused, by: "huda"))
        // The same after the last round.
        var done = j
        done.status = .completed
        XCTAssertEqual(open(done, "huda", bh(1, 9)), .payment(refused))
        XCTAssertNil(open(done, "omar", bh(1, 9)))
    }

    func testTheNewestPaymentOpensAfterItWasNotReceived() {
        let first = payment(.share, "sara", to: "ali", .rejected, sent: bh(1, 1))
        let again = payment(.repayment, "sara", to: "ali", .sent, sent: bh(1, 6))
        func share(_ payments: [JamiyaPayment]) -> (Jamiya, JamiyaShare) {
            let j = jamiya(payments: payments)
            return (j, j.ledger(now: bh(1, 7)).share(round: 1, member: "sara")!)
        }
        let (waiting, sent) = share([first, again])
        XCTAssertEqual(waiting.action(for: sent, by: "huda"), .payment(again))
        XCTAssertNil(waiting.refusedPayment(of: sent, for: "huda"))
        let second = payment(.repayment, "sara", to: "ali", .rejected, sent: bh(1, 6))
        let (twice, refused) = share([first, second])
        XCTAssertEqual(twice.refusedPayment(of: refused, for: "huda"), second)
        let (settled, paid) = share([first, payment(.repayment, "sara", to: "ali", sent: bh(1, 6))])
        XCTAssertNil(settled.refusedPayment(of: paid, for: "huda"))
    }

    func testACoverOrItsRepaymentThatWasNotReceived() {
        // Omar covered Sara, and Ali says it didn't arrive: for the host, Omar and Ali, not Sara.
        let cover = payment(.cover, "sara", by: "omar", to: "ali", .rejected, sent: bh(1, 6))
        let j = jamiya(payments: [cover]), share = j.ledger(now: bh(1, 9)).share(round: 1, member: "sara")!
        for person in ["huda", "omar", "ali"] { XCTAssertEqual(j.refusedPayment(of: share, for: person), cover, person) }
        XCTAssertNil(j.refusedPayment(of: share, for: "sara"))
        XCTAssertNil(share.rejected, "Sara isn't asked to record Omar's payment again")
        // Ali got Omar's cover, but Omar says Sara's repayment didn't arrive.
        let repayment = payment(.repayment, "sara", to: "omar", .rejected, sent: bh(1, 6))
        let covered = covered([repayment]), paid = covered.ledger(now: bh(1, 9)).share(round: 1, member: "sara")!
        XCTAssertEqual(covered.action(for: paid, by: "huda"), .payment(paid.cover!), "the cover's details lead to it")
        for person in ["huda", "sara", "omar"] { XCTAssertEqual(covered.refusedPayment(of: paid, for: person), repayment, person) }
        XCTAssertNil(covered.refusedPayment(of: paid, for: "ali"))
        for person in ["sara", "omar", "ali"] { XCTAssertNil(covered.action(for: paid, by: person), person) }
    }

    func testAReportSaysWhichPayment() {
        let j = jamiya(), amount = j.monthlyContribution.formatted()
        func line(_ p: JamiyaPayment) -> String { j.reportLine(for: p) { $0.capitalized } }
        XCTAssertEqual(line(payment(.share, "sara", to: "ali", .rejected)), "Sara's payment to Ali, round 1, \(amount): not received.")
        XCTAssertEqual(line(payment(.repayment, "sara", to: "omar", round: 2, .rejected)), "Sara's repayment to Omar, round 2, \(amount): not received.")
        XCTAssertEqual(line(payment(.cover, "sara", by: "omar", to: "ali", .rejected)), "Omar's payment to Ali for Sara, round 1, \(amount): not received.")
    }
}
