// JamiyaCardTests.swift
// What the cards on the Jam'iya tab say.

import XCTest
@testable import Benah

final class JamiyaCardTests: XCTestCase {
    private func jamiya(_ status: Jamiya.Status, joined: Int = 3) -> Jamiya {
        let all = ["ali", "sara", "huda"]
        return Jamiya(id: "j", name: "Office", hostId: "ali", memberIds: Array(all.prefix(joined)), memberCount: 3,
                      monthlyContribution: Money(dinars: 50), status: status, joinCode: "ABC123",
                      startDate: .now.addingTimeInterval(-2 * 86_400), turns: ["ali": 1, "sara": 2, "huda": 3],
                      currentRound: status == .active ? 1 : 0, ledgerStart: 1)
    }

    func testShortMoneyKeepsFilsOnlyWhenTheyMatter() {
        XCTAssertEqual(Money(dinars: 250).short, "BHD 250")
        XCTAssertEqual(Money(dinars: 3027).shortNumber, "3,027")
        XCTAssertEqual(Money(fils: 33_334).short, "BHD 33.334")
    }

    /// Someone invited holds a place, but hasn't joined.
    func testOpenPlacesAreTheOnesWithNobodyInThem() {
        var j = jamiya(.waiting, joined: 1)
        XCTAssertEqual(j.openPlaces, 2)
        j.memberIds = ["ali", "sara"]
        j.invitedIds = ["sara"]
        XCTAssertEqual(j.openPlaces, 1)
        XCTAssertEqual(j.joinedIds, ["ali"])
        j.memberIds = ["ali", "sara", "huda"]
        XCTAssertEqual(j.openPlaces, 0)
    }

    func testAWaitingCardSaysFromWhenToWhen() throws {
        func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
            try XCTUnwrap(BenahTime.calendar.date(from: DateComponents(year: year, month: month, day: day)))
        }
        var j = jamiya(.waiting)
        j.memberCount = 8
        j.startDate = try day(2026, 12, 31)
        XCTAssertEqual(j.runsText(now: try day(2026, 12, 1)), "31 Dec to 31 Jul")
        XCTAssertEqual(j.runsText(now: try day(2026, 12, 31)), "31 Dec to 31 Jul", "still today")
        XCTAssertEqual(j.runsText(now: try day(2027, 1, 1)), "Waiting to start")
        XCTAssertEqual(j.turnMonth(8), "Jul")
        j.memberCount = 14
        XCTAssertEqual(j.runsText(now: try day(2026, 12, 1)), "31 Dec 2026 to 31 Jan 2028")
        XCTAssertEqual(j.turnMonth(8), "Jul 2027")
        j.startDate = nil
        XCTAssertEqual(j.runsText(), "No start date yet")
        XCTAssertEqual(j.turnMonth(8), "Round 8")
    }

    // MARK: - Status, groups and filters

    /// Finished; everything confirmed except the changes.
    private func finished(_ change: (inout [String: JamiyaPayment]) -> Void = { _ in }) -> Jamiya {
        var j = jamiya(.completed)
        j.startDate = .now.addingTimeInterval(-150 * 86_400)
        j.currentRound = 3
        var all: [String: JamiyaPayment] = [:]
        for round in 1...3 {
            let receiver = j.recipient(ofRound: round)!
            for member in j.memberIds where member != receiver {
                all["\(round)-\(member)"] = JamiyaPayment(id: "\(round)-\(member)", kind: .share, round: round, memberId: member, payerId: member,
                                                          receiverId: receiver, method: .cash, status: .confirmed, sentAt: j.date(ofRound: round))
            }
        }
        change(&all)
        j.payments = all
        return j
    }
    private func filters(_ j: Jamiya, _ uid: String) -> [JamiyaFilter] {
        JamiyaFilter.allCases.filter { $0 != .all && $0.keeps(j, for: uid) }
    }

    func testTheFilters() {
        XCTAssertEqual(JamiyaFilter.allCases.map(\.rawValue), ["All", "Needs action", "In progress", "Waiting to start"])
    }

    /// Every card on the tab is in a filter besides All; what's in Completed is in none.
    /// Only under All: a finished one where I just wait for someone to confirm my payment.
    func testNoCardIsLeftOutOfTheFilters() {
        var soon = jamiya(.active), running = jamiya(.active)
        soon.startDate = .now.addingTimeInterval(3 * 86_400)
        running.startDate = .now.addingTimeInterval(-60)
        var answered = running
        answered.payments = ["p": payment(.confirmed)]
        let all = [jamiya(.waiting, joined: 2), jamiya(.waiting), soon, running, answered, finished(),
                   finished { $0["1-sara"] = nil }, finished { $0["1-sara"]!.status = .sent }]
        for (place, j) in all.enumerated() {
            for uid in j.memberIds {
                let onlyWaits = place == 7 && uid == "sara"
                XCTAssertEqual(filters(j, uid).isEmpty, j.isPutAway(for: uid) || onlyWaits, "\(uid), number \(place)")
            }
        }
    }

    func testANameLongerThanTheLimitStaysUntilItIsChanged() {
        let old = String(repeating: "a", count: 40)
        XCTAssertNil(JamiyaRules.nameProblem(old, original: old))
        XCTAssertNotNil(JamiyaRules.nameProblem(old))
        XCTAssertNotNil(JamiyaRules.nameProblem(String(old.dropLast()), original: old))
        XCTAssertNil(JamiyaRules.nameProblem(String(old.prefix(30)), original: old))
        XCTAssertNotNil(JamiyaRules.nameProblem("  "))
    }

    func testWaitingSaysHowManyJoined() {
        let j = jamiya(.waiting, joined: 2)
        XCTAssertEqual(j.cardStatus(for: "ali"), .init(text: "2 of 3 joined"))
        XCTAssertEqual(filters(j, "ali"), [.waiting])
        var full = jamiya(.active)
        full.startDate = .now.addingTimeInterval(3 * 86_400)
        XCTAssertEqual(full.cardStatus(for: "sara").tone, .plain)
        XCTAssertEqual(filters(full, "sara"), [.waiting], "full, but not begun")
    }

    func testActiveStatusSaysWhatIHaveToDo() {
        // Round 1 goes to Ali, so he has nothing to pay. It was due two days ago.
        var j = jamiya(.active)
        XCTAssertEqual(j.cardStatus(for: "ali"), .init(text: "Round 1 of 3"))
        XCTAssertEqual(j.cardStatus(for: "sara"), .init(text: "Late", tone: .red))
        XCTAssertEqual(filters(j, "ali"), [.inProgress])
        XCTAssertEqual(filters(j, "sara"), [.needsAction, .inProgress])
        j.startDate = .now.addingTimeInterval(-60)
        XCTAssertEqual(j.cardStatus(for: "sara"), .init(text: "Pay BHD 50", tone: .yellow))
        j.payments = ["p": payment(.sent)]
        XCTAssertEqual(j.cardStatus(for: "ali"), .init(text: "To check", tone: .yellow))
        XCTAssertEqual(filters(j, "ali"), [.needsAction, .inProgress])
        XCTAssertEqual(j.cardStatus(for: "sara"), .init(text: "Round 1 of 3"))
    }

    private func swap(from: String, to: [String], _ kind: SwapRequest.Kind = .direct, accepted: [String]? = nil) -> SwapRequest {
        let rounds = ["ali": 1, "sara": 2, "huda": 3]
        return SwapRequest(id: "s", fromUserId: from, toUserIds: to, kind: kind, fromRound: rounds[from],
                           toRound: kind == .direct ? rounds[to[0]] : nil, wantsLater: kind == .group ? true : nil, acceptedIds: accepted)
    }

    func testChooseTurnUntilIHaveOne() {
        var j = jamiya(.waiting, joined: 2)
        j.turns["sara"] = nil
        XCTAssertEqual(j.cardStatus(for: "sara"), .init(text: "Choose turn", tone: .yellow))
        XCTAssertEqual(filters(j, "sara"), [.needsAction, .waiting])
        XCTAssertEqual(filters(j, "ali"), [.waiting], "a Jam'iya I host that isn't full isn't an action")
        j.invitedIds = ["sara"]
        XCTAssertFalse(j.mustChooseTurn("sara"), "only invited")
    }

    func testSwapRequestWaitsForMyAnswer() {
        let j = jamiya(.waiting)
        let request = [swap(from: "ali", to: ["sara"])]
        XCTAssertEqual(j.cardStatus(for: "sara", swaps: request), .init(text: "Swap request", tone: .yellow))
        XCTAssertTrue(JamiyaFilter.needsAction.keeps(j, for: "sara", swaps: request))
        XCTAssertFalse(JamiyaFilter.needsAction.keeps(j, for: "ali", swaps: request), "I'm the one waiting")
        XCTAssertFalse(JamiyaFilter.needsAction.keeps(j, for: "sara"), "not loaded yet")
    }

    func testGroupSwapNeedsMeOnceSomeoneAccepted() {
        let j = jamiya(.waiting)
        XCTAssertFalse(j.needsAction(from: "ali", swaps: [swap(from: "ali", to: ["sara", "huda"], .group)]))
        XCTAssertTrue(j.needsAction(from: "ali", swaps: [swap(from: "ali", to: ["sara", "huda"], .group, accepted: ["huda"])]))
    }

    func testMoneyComesBeforeASwap() {
        let j = jamiya(.active)
        XCTAssertEqual(j.cardStatus(for: "sara", swaps: [swap(from: "huda", to: ["sara"])]).text, "Late")
        XCTAssertTrue(j.canHaveSwaps("sara"))
        XCTAssertFalse(j.canHaveSwaps("ali"), "his round is this one")
    }

    func testARefusedPaymentNeedsMeAgain() {
        var j = jamiya(.active)
        j.startDate = .now.addingTimeInterval(-60)
        j.payments = ["p": payment(.rejected)]
        XCTAssertEqual(filters(j, "sara"), [.needsAction, .inProgress])
        j.payments = ["p": payment(.sent)]
        XCTAssertEqual(filters(j, "sara"), [.inProgress], "waiting for Ali")
    }

    func testAnOldDebtInARunningJamiya() {
        var j = jamiya(.active)
        j.startDate = .now.addingTimeInterval(-32 * 86_400)
        j.currentRound = 2
        j.payments = ["p": payment(.confirmed)]
        XCTAssertEqual(j.cardStatus(for: "ali").text.hasPrefix("Owed") || j.cardStatus(for: "ali").tone != .plain, true)
        XCTAssertEqual(j.cardStatus(for: "huda"), .init(text: "Owe BHD 50", tone: .red))
        XCTAssertEqual(filters(j, "huda"), [.needsAction, .inProgress])
        XCTAssertTrue(filters(j, "ali").contains(.needsAction))
    }

    func testFinishedAndSettledIsPutAway() {
        let j = finished()
        XCTAssertEqual(j.cardStatus(for: "ali"), .init(text: "Completed"))
        for uid in j.memberIds {
            XCTAssertTrue(j.isPutAway(for: uid))
            XCTAssertEqual(filters(j, uid), [])
        }
        XCTAssertFalse(jamiya(.active).isPutAway(for: "ali"))
    }

    func testFinishedWithADebtStaysForBothSides() {
        // Sara never paid Ali's round.
        let j = finished { $0["1-sara"] = nil }
        XCTAssertEqual(j.cardStatus(for: "sara"), .init(text: "Owe BHD 50", tone: .red))
        XCTAssertEqual(j.cardStatus(for: "ali"), .init(text: "Owed BHD 50"))
        XCTAssertEqual(filters(j, "sara"), [.needsAction], "its rounds are over: not in progress")
        XCTAssertEqual(filters(j, "ali"), [.needsAction], "Sara still owes Ali")
        XCTAssertFalse(j.isPutAway(for: "sara"))
        XCTAssertFalse(j.isPutAway(for: "ali"))
        XCTAssertTrue(j.isPutAway(for: "huda"), "nothing to do with Huda")
    }

    func testFinishedWithAnUnconfirmedPaymentIsNotCompleted() {
        let j = finished { $0["1-sara"]!.status = .sent }
        XCTAssertEqual(j.cardStatus(for: "ali"), .init(text: "To check", tone: .yellow))
        XCTAssertEqual(j.cardStatus(for: "sara"), .init(text: "Not confirmed"))
        XCTAssertFalse(j.isPutAway(for: "ali"))
        XCTAssertFalse(j.isPutAway(for: "sara"))
        XCTAssertTrue(j.isPutAway(for: "huda"))
        XCTAssertEqual(filters(j, "ali"), [.needsAction])
        XCTAssertEqual(filters(j, "sara"), [])
    }

    // MARK: - The order of the cards

    private func named(_ id: String, _ j: Jamiya) -> Jamiya { var j = j; j.id = id; return j }

    func testWhatNeedsMeComesFirst() {
        // Ali: round 1 is his, Sara pays him.
        var late = jamiya(.active); late.turns = ["sara": 1, "ali": 2, "huda": 3]
        var pay = late; pay.startDate = .now.addingTimeInterval(-60)
        let check = finished { $0["1-sara"]!.status = .sent }
        var choose = jamiya(.waiting, joined: 2); choose.turns["ali"] = nil
        let waiting = jamiya(.waiting, joined: 2)
        let unconfirmed = finished { $0["2-ali"]!.status = .sent }
        var notBegun = jamiya(.active); notBegun.startDate = .now.addingTimeInterval(3 * 86_400)
        let all = [named("8", unconfirmed), named("7a", waiting), named("7b", notBegun), named("6", jamiya(.active)), named("5", jamiya(.waiting)),
                   named("4", choose), named("3", check), named("2", pay), named("1", late)]
        let swaps = ["5": [swap(from: "sara", to: ["ali"])]]
        XCTAssertEqual(all.inCardOrder(for: "ali", swaps: swaps).map(\.id), ["1", "2", "3", "4", "5", "6", "7a", "7b", "8"])
    }

    func testACompletedOneWithAPaymentToCheckBeatsARunningOneWithNothing() {
        let check = named("office", finished { $0["1-sara"]!.status = .sent; $0["1-huda"]!.status = .sent })
        XCTAssertEqual([named("family", jamiya(.active)), check].inCardOrder(for: "ali").map(\.id), ["office", "family"])
        XCTAssertEqual(check.myAction("ali")?.line, "2 payments to check")
        XCTAssertEqual(check.cardStatus(for: "ali").text, "To check")
    }

    func testOwingComesBeforeChecking() {
        // Ali never paid Sara's round, and Huda's payment to him waits for his answer.
        let j = finished { $0["2-ali"] = nil; $0["1-huda"]!.status = .sent }
        XCTAssertEqual(j.myAction("ali"), .owe(Money(dinars: 50)))
        XCTAssertEqual(j.cardStatus(for: "ali"), .init(text: "Owe BHD 50", tone: .red))
        XCTAssertEqual(j.myAction("ali")?.line, "You owe BHD 50")
        XCTAssertEqual(filters(j, "ali"), [.needsAction])
    }

    /// Whatever I have to do in a Jam'iya, Home shows the tag of its card.
    func testHomeAndTheCardSayTheSame() {
        // Round 1 is Sara's: Ali pays her, and Huda may have paid Ali's round 2 early.
        func running(daysAgo: Double, check: Bool) -> Jamiya {
            var j = jamiya(.active)
            j.startDate = .now.addingTimeInterval(-daysAgo * 86_400)
            j.turns = ["sara": 1, "ali": 2, "huda": 3]
            if check {
                j.payments = ["early": JamiyaPayment(id: "early", kind: .share, round: 2, memberId: "huda", payerId: "huda", receiverId: "ali",
                                                     method: .cash, status: .sent, sentAt: .now)]
            }
            return j
        }
        var soon = jamiya(.active)
        soon.startDate = .now.addingTimeInterval(2 * 86_400)
        var turn = jamiya(.waiting)
        turn.turns["ali"] = nil
        let cases: [(String, Jamiya, String, BadgeTone, HomeActivity.MoneyStep?)] = [
            ("owes and checks", finished { $0["2-ali"] = nil; $0["1-huda"]!.status = .sent }, "Owe BHD 50", .danger, .owe),
            ("owes", finished { $0["2-ali"] = nil }, "Owe BHD 50", .danger, .owe),
            ("checks", finished { $0["1-huda"]!.status = .sent }, "To check", .warning, .toCheck),
            ("pays", running(daysAgo: 0, check: false), "Pay BHD 50", .warning, .toPay),
            ("pays and checks", running(daysAgo: 0, check: true), "Pay BHD 50", .warning, .toCheck),
            ("late", running(daysAgo: 2, check: false), "Late", .danger, .toPay),
            ("late and checks", running(daysAgo: 2, check: true), "Late", .danger, .toCheck),
            ("chooses a turn", turn, "Choose turn", .warning, nil),
        ]
        for (name, j, text, tone, money) in cases {
            let home = HomeActivity(jamiya: j, me: "ali")
            XCTAssertEqual(j.cardStatus(for: "ali").text, text, name)
            XCTAssertEqual(home.badge, text, name)
            XCTAssertEqual(home.badgeTone, tone, name)
            XCTAssertEqual(home.money, money, "the place on Home stays: \(name)")
            XCTAssertEqual(home.needsAction, money != nil, name)
        }
        // Running, but its first day hasn't come: nothing to pay yet.
        XCTAssertEqual(HomeActivity(jamiya: soon, me: "sara").badge, soon.cardStatus(for: "sara").text)
        XCTAssertEqual(HomeActivity(jamiya: soon, me: "sara").badge, "Starts in 2 days")
    }

    func testCompletedCardSaysWhenItRan() throws {
        var j = finished()
        j.startDate = try XCTUnwrap(BenahTime.calendar.date(from: DateComponents(year: 2026, month: 9, day: 1)))
        XCTAssertEqual(j.endMonth, "Nov 2026")
        XCTAssertEqual(j.monthsItRan, "Sep – Nov")
        j.startDate = try XCTUnwrap(BenahTime.calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        XCTAssertEqual(j.monthsItRan, "Nov 2026 – Jan 2027")
    }

    func testTheSameRankKeepsItsOrder() {
        let all = ["a", "b", "c"].map { named($0, jamiya(.active)) }
        XCTAssertEqual(all.inCardOrder(for: "ali").map(\.id), ["a", "b", "c"])
    }

    func testTurnIsLeftOutInMyOwnRound() {
        XCTAssertNil(jamiya(.active).cardTurn(for: "ali"))
        XCTAssertEqual(jamiya(.active).cardTurn(for: "sara")?.hasPrefix("Your turn: "), true)
    }

    // MARK: - Red, yellow and green members

    private func share(_ state: JamiyaShare.State, coveredBy: String? = nil) -> JamiyaShare {
        JamiyaShare(round: 1, memberId: "sara", receiverId: "ali", creditorId: coveredBy ?? "ali", coveredBy: coveredBy,
                    isDebt: false, state: state)
    }
    private func payment(_ status: JamiyaPayment.Status) -> JamiyaPayment {
        JamiyaPayment(id: "p", kind: .share, round: 1, memberId: "sara", payerId: "sara", receiverId: "ali",
                      method: .cash, status: status, sentAt: .now)
    }

    func testRedIsLateOwedOrNotReceived() {
        let late = MemberPaymentMark(share(.late(daysLeft: 1)))
        XCTAssertEqual(late.section, .problem)
        XCTAssertEqual(late.note, "1 day left")
        XCTAssertEqual(MemberPaymentMark(share(.owed)).section, .problem)
        var refused = share(.unpaid)
        refused.rejected = payment(.rejected)
        XCTAssertEqual(MemberPaymentMark(refused).section, .problem)
    }

    func testYellowIsUnpaidThenAClockOnceSent() {
        XCTAssertEqual(MemberPaymentMark(share(.unpaid)).section, .pending)
        XCTAssertNil(MemberPaymentMark(share(.unpaid)).icon)
        let sent = MemberPaymentMark(share(.waiting(payment(.sent))))
        XCTAssertEqual(sent.section, .pending)
        XCTAssertEqual(sent.icon, .clock)
        XCTAssertEqual(MemberPaymentMark(share(.waiting(payment(.sent))), toCheck: true).note, "To check")
    }

    func testGreenIsEverythingSettled() {
        for state in [JamiyaShare.State.paid, .forgiven, .cancelled(round: 2)] {
            XCTAssertEqual(MemberPaymentMark(share(state)).section, .settled)
        }
        XCTAssertEqual(MemberPaymentMark(share(.owed, coveredBy: "huda")).section, .settled)
    }
}
