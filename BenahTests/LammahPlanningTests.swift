// LammahPlanningTests.swift
// Checks which day(s) a people-first Lammah puts forward once everyone shared their days,
// and the limits on how many people can be invited.
// These run without Firebase: press ⌘U in Xcode.

import XCTest
@testable import Benah

final class LammahPlanningTests: XCTestCase {
    /// Day 1, 2, 3… of a made-up month (midnight, Bahrain time).
    private func day(_ number: Int) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: 2027, month: 1, day: number)) ?? BenahTime.today
    }

    private func times(_ days: [Int], _ parts: [DayPart] = DayPart.allCases) -> [DayTimes] {
        days.map { DayTimes(day: day($0), parts: parts) }
    }

    /// A people-first Lammah whose members answered with the given free days.
    private func lammah(candidates: [Int], answers: [String: [DayTimes]]) -> Lammah {
        var lammah = Lammah(id: "l1", title: "Test", hostId: "a", participantIds: Array(answers.keys).sorted(),
                            approach: .dateFirst, joinCode: "L-TEST1")
        lammah.candidateDates = candidates.map(day)
        lammah.availability = answers
        return lammah
    }

    // MARK: - Which days go forward

    func testOneDayEveryoneIsFreeIsPickedWithoutAVote() {
        let l = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2]), "b": times([2, 3]), "c": times([2])])
        XCTAssertEqual(l.datePlan, .confirm(day(2)))
    }

    func testSeveralDaysEveryoneIsFreeGoToAVote() {
        let l = lammah(candidates: [1, 2, 3, 4], answers: ["a": times([1, 2, 3]), "b": times([2, 3]), "c": times([2, 3, 4])])
        XCTAssertEqual(l.datePlan, .vote([day(2), day(3)]))
    }

    func testWithNoCommonDayTheDaysMostPeopleAreFreeGoToAVote() {
        // A free 1 and 2 · B free 2 and 3 · C free 3 and 4 → vote on 2 and 3.
        let l = lammah(candidates: [1, 2, 3, 4], answers: ["a": times([1, 2]), "b": times([2, 3]), "c": times([3, 4])])
        XCTAssertEqual(l.datePlan, .vote([day(2), day(3)]))
    }

    func testASingleBestDayStillGoesToAVoteWhenSomeoneCannotMakeIt() {
        let l = lammah(candidates: [1, 2, 3], answers: ["a": times([1]), "b": times([1, 2]), "c": times([3])])
        XCTAssertEqual(l.datePlan, .vote([day(1)]))
    }

    func testEveryoneFreeOnADayButAtDifferentTimesIsNotAgreement() {
        let l = lammah(candidates: [1, 2], answers: ["a": times([1], [.morning]), "b": times([1], [.isha]),
                                                     "c": times([1, 2], [.morning, .isha])])
        // Everyone is free on day 1 but no time works for all, so it is voted on, not picked.
        XCTAssertEqual(l.datePlan, .vote([day(1)]))
    }

    func testMembersWhoCannotMakeAnyDayDoNotBlockAgreement() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([2]), "c": []])
        l.unavailableIds = ["c"]
        XCTAssertEqual(l.datePlan, .confirm(day(2)))
    }

    func testNobodyFreeMeansNoPlan() {
        var l = lammah(candidates: [1, 2], answers: ["a": [], "b": []])
        l.unavailableIds = ["a", "b"]
        XCTAssertEqual(l.datePlan, .noDays)
    }

    // MARK: - Applying the plan

    func testApplyingAVoteOpensTheDateVoteOnThoseDays() {
        var l = lammah(candidates: [1, 2, 3, 4], answers: ["a": times([1, 2]), "b": times([2, 3]), "c": times([3, 4])])
        l.applyDatePlan()
        XCTAssertEqual(l.stage, .dateVote)
        XCTAssertEqual(l.candidateDates, [day(2), day(3)])
        XCTAssertTrue(l.dateVotes.isEmpty)
    }

    func testApplyingAgreementConfirmsTheDayAndMovesToThePlace() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([2])])
        l.applyDatePlan()
        XCTAssertEqual(l.stage, .venueVote)
        XCTAssertEqual(l.confirmedDate, day(2))
        XCTAssertEqual(l.isDateVoteClosed, true)
    }

    func testNothingHappensWhileSomeoneHasNotAnswered() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([2])])
        l.participantIds.append("c") // accepted, has not shared days yet
        l.applyDatePlan()
        XCTAssertEqual(l.stage, .collectingAvailability)
    }

    func testNothingHappensWhileSomeoneIsStillInvited() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([2])])
        l.participantIds.append("c")
        l.invitedIds = ["c"]
        l.applyDatePlan()
        XCTAssertEqual(l.stage, .collectingAvailability)
    }

    // MARK: - Times that can be picked

    func testADayOfferedAtOneTimeOffersOnlyThatTime() {
        var l = lammah(candidates: [25], answers: ["a": times([25], [.asr])])
        l.placeTimes = [DayTimes(day: day(25), parts: [.asr])]
        XCTAssertEqual(l.offeredParts(on: day(25)), [.asr])
    }

    // MARK: - Who has shared their days

    func testSharedCountIsOutOfEveryoneIncludingInvitedPeople() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1]), "b": times([2])])
        l.participantIds.append("c") // invited, hasn't joined or shared
        l.invitedIds = ["c"]
        XCTAssertEqual(l.answeredAvailabilityCount, 2)
        XCTAssertEqual(l.everyoneCount, 3)
        XCTAssertEqual(l.waitingForAvailabilityIncludingInvited, ["c"])
    }

    func testReminderListLeavesOutTheHostAndPeopleWhoAnswered() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": [], "c": times([1])])
        l.unavailableIds = ["b"]
        l.participantIds.append("d") // accepted, hasn't shared
        XCTAssertEqual(l.waitingForAvailabilityIncludingInvited, ["d"])
    }

    // MARK: - Place vote tie

    private func venueVote(votes: [String: String]) -> Lammah {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1]), "c": times([1]), "d": times([1])])
        l.stage = .venueVote
        l.venues = [Venue(id: "v1", name: "Farm", suggestedBy: "a"), Venue(id: "v2", name: "Chalet", suggestedBy: "a"),
                    Venue(id: "v3", name: "Beach", suggestedBy: "a")]
        l.venueVoteOpen = true
        l.venueVotes = votes
        return l
    }

    func testEvenSplitAfterEveryoneVotedIsATie() {
        let l = venueVote(votes: ["a": "v1", "b": "v1", "c": "v2", "d": "v2"])
        XCTAssertEqual(Set(l.venueTie.map(\.id)), ["v1", "v2"])
    }

    func testNoTieWhileSomeoneHasNotVoted() {
        let l = venueVote(votes: ["a": "v1", "b": "v2", "c": "v1"])
        XCTAssertTrue(l.venueTie.isEmpty)
    }

    func testClearWinnerIsNotATie() {
        let l = venueVote(votes: ["a": "v1", "b": "v1", "c": "v1", "d": "v2"])
        XCTAssertTrue(l.venueTie.isEmpty)
    }

    func testThreeWayTieListsAllThree() {
        var l = venueVote(votes: ["a": "v1", "b": "v2", "c": "v3"])
        l.participantIds = ["a", "b", "c"]
        XCTAssertEqual(Set(l.venueTie.map(\.id)), ["v1", "v2", "v3"])
    }

    // MARK: - Invite limits

    func testInviteLimitsAreThreeToFifty() {
        XCTAssertEqual(LammahRules.minInvites, 3)
        XCTAssertEqual(LammahRules.maxInvites, 50)
    }
}
