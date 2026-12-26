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

    func testTheHostDecidesOnlyAfterThreeDaysAndNeverForTheirOwnPayment() {
        let saras = payment(.share, "sara", to: "ali", .sent), hosts = payment(.share, "huda", to: "ali", .sent)
        let j = jamiya(payments: [saras, hosts])
        XCTAssertTrue(j.canAnswer(saras, by: "ali", now: bh(1, 1)))
        XCTAssertFalse(j.canAnswer(saras, by: "sara", now: bh(1, 9)))
        XCTAssertFalse(j.canAnswer(saras, by: "huda", now: bh(1, 4, 11)))
        XCTAssertTrue(j.canAnswer(saras, by: "huda", now: bh(1, 4, 13)))
        XCTAssertFalse(j.canAnswer(hosts, by: "huda", now: bh(1, 9)))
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
        XCTAssertEqual(rows.map(\.badge), ["You owe"])
        XCTAssertTrue(HomeViewModel.finishedNeedingMe([done], me: "ali").isEmpty, "Ali owes nothing")

        // Three invitations are waiting too: the debt still comes first, inside the 3 rows Home shows.
        let invitations = (1...3).map { n in
            var row = HomeActivity(invitation: other("i\(n)", dinars: 10), hostName: "Ali")
            row.needsAction = true
            return row
        }
        XCTAssertEqual(HomeViewModel.debtsFirst(invitations + rows).first?.id, rows.first?.id)
        XCTAssertEqual(HomeViewModel.debtsFirst(invitations + rows).count, 4)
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
}
