// LammahPlanningTests.swift
// Checks which day(s) a people-first Lammah puts forward once everyone shared their days,
// and the limits on how many people can be invited.
// These run without Firebase: press ⌘U in Xcode.

import XCTest
@testable import Benah

final class LammahPlanningTests: XCTestCase {
    /// The times are written as they were picked, never as "Night" or "Afternoon".
    func testPickedTimesAreWrittenByName() {
        XCTAssertEqual([DayPart.isha, .maghrib].summary, "Maghrib + Isha")
        XCTAssertEqual([DayPart.dhuhr, .asr].summary, "Dhuhr + Asr")
        XCTAssertEqual([DayPart.dhuhr, .asr, .maghrib].summary, "Dhuhr + Asr + Maghrib")
        XCTAssertEqual([DayPart.isha].summary, "Isha")
        XCTAssertEqual(DayPart.allCases.summary, "No time set")
    }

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

    func testAttendanceReminderIsDoneOnceAnswered() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1])])
        l.stage = .confirmed
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .attendance, me: "b"), .open)
        l.attendance = ["b": true]
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .attendance, me: "b"), .alreadyDone(.attendance))
    }

    // MARK: - A time that doesn't suit

    func testAMemberIsToldWhenTheSetTimeIsNotOneTheyGave() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1], [.asr]),
                                                  "c": times([1], [.maghrib])])
        l.stage = .confirmed
        l.confirmedDate = day(1)
        l.confirmedParts = [.maghrib]
        XCTAssertTrue(l.needsDateFitAnswer("b"))
        XCTAssertFalse(l.needsDateFitAnswer("c"))
        XCTAssertFalse(l.needsDateFitAnswer("a"))
    }

    func testTheHostIsToldOnlyAboutATimeThatAVoteSettledOn() {
        var l = lammah(candidates: [1], answers: ["a": times([1], [.asr]), "b": times([1], [.maghrib])])
        l.stage = .confirmed
        l.confirmedDate = day(1)
        l.confirmedParts = [.maghrib]
        XCTAssertFalse(l.needsDateFitAnswer("a"))
        l.timeVotes = ["b": DayPart.maghrib.rawValue]
        XCTAssertTrue(l.needsDateFitAnswer("a"))
        XCTAssertTrue(l.timeNotGiven("a", .maghrib, on: day(1)))
        XCTAssertFalse(l.timeNotGiven("a", .asr, on: day(1)))
    }

    func testAPlaceFirstHostIsFreeOnTheDaysTheyAdd() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1])])
        l.approach = .placeFirst
        l.addDays(times([2]))
        XCTAssertEqual(l.availability["a"], times([1, 2]))
        XCTAssertEqual(l.waitingForAvailability, ["b"])
        l.removeDays([day(1), day(2)])
        XCTAssertFalse((l.staleAvailabilityIds ?? []).contains("a"))
    }

    func testPlaceFirstCalendarsDoNotCountTheHost() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1])])
        XCTAssertEqual(l.countedPickers(on: day(1)).sorted(), ["a", "b"])
        l.approach = .placeFirst
        XCTAssertEqual(l.countedPickers(on: day(1)), ["b"])
    }

    func testAPlaceFirstHostVotesOnADateDrawButNotOnTheTime() {
        var l = dateVote(votes: ["b": 1])
        l.approach = .placeFirst
        XCTAssertTrue(l.votesOnDate("a"))
        XCTAssertTrue(l.waitingForDateVote.contains("a"))
        l.timeVoteDay = day(1)
        XCTAssertFalse(l.votesOnDate("a"))
        XCTAssertFalse(l.waitingForDateVote.contains("a"))
    }

    // MARK: - No good time

    func testABigClashInTimesMakesTheHostEdit() {
        let l = lammah(candidates: [1, 2], answers: [
            "a": times([1], [.asr]) + times([2], [.isha]),
            "b": times([1], [.isha]) + times([2], [.asr]),
            "c": times([1]) + times([2], [.dhuhr]),
            "d": times([1], [.morning]) + times([2])
        ])
        XCTAssertEqual(l.bestTimeCount, 2)
        XCTAssertTrue(l.hasNoWorkableTime)
    }

    func testATimeThatSuitsMostPeopleIsNotABigClash() {
        let l = lammah(candidates: [1], answers: ["a": times([1], [.asr]), "b": times([1], [.asr]),
                                                  "c": times([1], [.isha])])
        XCTAssertFalse(l.hasNoWorkableTime)
    }

    func testSameDaySplitBetweenTwoTimesOpensAVote() {
        let l = lammah(candidates: [1], answers: ["a": times([1], [.asr]), "b": times([1], [.asr]),
                                                  "c": times([1], [.isha]), "d": times([1], [.isha])])
        XCTAssertEqual(l.timeClashDay, day(1))
        XCTAssertEqual(l.timeOptions, [.asr, .isha])
        XCTAssertFalse(l.hasNoWorkableTime)
        XCTAssertTrue(l.canVoteOnTime)
    }

    func testTiedDaysCarryTheTimeThatWasPickedMost() {
        let l = lammah(candidates: [1, 2], answers: [
            "a": times([1], [.asr]) + times([2], [.isha]),
            "b": times([1], [.asr]) + times([2], [.isha]),
            "c": times([1], [.asr]) + times([2], [.dhuhr])
        ])
        XCTAssertEqual(l.leadingParts(on: day(1)), [.asr])
        XCTAssertEqual(l.leadingParts(on: day(2)), [.isha])
        XCTAssertEqual(l.missedTime("c", on: day(2)), .isha)
        XCTAssertNil(l.missedTime("a", on: day(2)))
    }

    func testLevelTimesAreCalledADrawAndNamed() {
        let l = lammah(candidates: [1], answers: ["a": times([1], [.asr]), "b": times([1], [.isha])])
        XCTAssertEqual(l.timeClashText(on: day(1)).title, "It's a draw")
        XCTAssertTrue(l.timeClashText(on: day(1)).message.contains("\(DayPart.asr.name) and \(DayPart.isha.name)"))
    }

    func testNobodySharingADateAndTimeLeavesOnlyEditing() {
        let days = lammah(candidates: [1, 2], answers: ["a": times([1]), "b": times([2])])
        XCTAssertTrue(days.nobodyMatches)
        XCTAssertTrue(days.hasNoWorkableTime)
        let sameDay = lammah(candidates: [1], answers: ["a": times([1], [.asr]), "b": times([1], [.isha])])
        XCTAssertTrue(sameDay.hasNoWorkableTime)
        let shared = lammah(candidates: [1, 2], answers: ["a": times([1], [.asr]), "b": times([1], [.asr]),
                                                          "c": times([2])])
        XCTAssertFalse(shared.nobodyMatches)
    }

    func testNoMatchSaysWhenEveryoneAgreedOnTheDate() {
        let sameDay = lammah(candidates: [1], answers: ["a": times([1], [.asr]), "b": times([1], [.isha])])
        XCTAssertEqual(sameDay.noMatchText.title, "The times don't match")
        let apart = lammah(candidates: [1, 2], answers: ["a": times([1]), "b": times([2])])
        XCTAssertEqual(apart.noMatchText.title, "No date or time matches")
    }

    func testNoVoteWithMoreTiedDaysThanVoters() {
        let two = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2, 3]), "b": times([1, 2, 3])])
        XCTAssertFalse(two.canVoteOnDraw)
        let three = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2, 3]), "b": times([1, 2, 3]),
                                                            "c": times([1, 2, 3])])
        XCTAssertTrue(three.canVoteOnDraw)
    }

    // MARK: - Removing a suggested place

    func testRemovingASuggestionKeepsOtherVotes() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1]), "c": times([1])])
        l.venues = [Venue(id: "v1", name: "Farm", suggestedBy: "a"), Venue(id: "v2", name: "Chalet", suggestedBy: "b")]
        l.venueVotes = ["a": "v1", "b": "v2"]
        XCTAssertEqual(l.removeVenueKeepingVotes("v2"), ["b"])
        XCTAssertEqual(l.venues.map(\.id), ["v1"])
        XCTAssertEqual(l.venueVotes, ["a": "v1"])
    }

    func testOnlyTheMemberWhoSuggestedARemovedPlaceIsTold() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1]), "c": times([1])])
        let farm = Venue(id: "v1", name: "Farm", suggestedBy: "a")
        let chalet = Venue(id: "v2", name: "Chalet", suggestedBy: "b")
        let beach = Venue(id: "v3", name: "Beach", suggestedBy: "b")
        XCTAssertEqual(l.membersWhoSuggested([farm, chalet, beach], except: "a"), ["b"])
        XCTAssertEqual(l.membersWhoSuggested([farm], except: "a"), [])
        // Someone who has left isn't told.
        l.participantIds.removeAll { $0 == "b" }
        XCTAssertEqual(l.membersWhoSuggested([chalet], except: "a"), [])
    }

    // MARK: - Choosing again after a tie

    func testAnOutsiderVotingAgainBreaksTheTie() {
        var l = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2, 3])])
        l.participantIds = ["a", "b", "c", "d", "e"]
        l.stage = .dateVote
        let days = l.candidateDates.sorted()
        l.dateVotes = ["a": days[0], "b": days[0], "c": days[1], "d": days[1], "e": days[2]]
        l.settleDateVote()
        XCTAssertEqual(l.dateTieOutsiders, ["e"])
        l.revoteIds = ["e"]
        l.dateVoteClosed = nil
        l.settleDateVote()
        XCTAssertFalse(l.isDateVoteClosed)
        l.dateVotes["e"] = days[0]
        l.revoteIds = []
        l.settleDateVote()
        XCTAssertEqual(l.confirmedDate, days[0])
    }

    // MARK: - Going on without someone

    func testNobodyIsToldAnythingBeforeThereIsADate() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([1, 2]), "c": []])
        l.stage = .dateVote
        XCTAssertFalse(l.needsDateFitAnswer("c"))
        l.movedOnWithoutIds = ["c"]
        XCTAssertFalse(l.needsDateFitAnswer("c"))
    }

    // MARK: - Removing someone

    func testRemovingTheLastPersonWaitedForLetsTheHostGoOn() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2])])
        l.participantIds = ["a", "b"]
        XCTAssertEqual(l.waitingForAvailabilityIncludingInvited, ["b"])
        l.removePerson("b")
        XCTAssertTrue(l.waitingForAvailabilityIncludingInvited.isEmpty)
        XCTAssertEqual(l.participantIds, ["a"])
    }

    // MARK: - Which days go forward

    func testOneDayEveryoneIsFreeIsPickedWithoutAVote() {
        let l = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2]), "b": times([2, 3]), "c": times([2])])
        XCTAssertEqual(l.datePlan, .confirm(day(2)))
    }

    func testSeveralDaysEveryoneIsFreeAreADraw() {
        let l = lammah(candidates: [1, 2, 3, 4], answers: ["a": times([1, 2, 3]), "b": times([2, 3]), "c": times([2, 3, 4])])
        XCTAssertEqual(l.datePlan, .draw([day(2), day(3)]))
    }

    func testWithNoCommonDayTheFewestDaysThatIncludeEveryoneAreOffered() {
        // A free 1,2 · B free 2,4 · C free 1,3 → days 1 and 2 include all three.
        let l = lammah(candidates: [1, 2, 3, 4], answers: ["a": times([1, 2]), "b": times([2, 4]), "c": times([1, 3])])
        XCTAssertEqual(l.datePlan, .draw([day(1), day(2)]))
        XCTAssertEqual(l.suggestedVoteDays, [day(1), day(2)])
    }

    func testFewestDaysPrefersTheDaysMostPeopleAreFree() {
        // Day 1 alone is picked most, but C needs day 3.
        let l = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2]), "b": times([1]), "c": times([3])])
        XCTAssertEqual(l.datePlan, .noCommonDay(day(1)))
    }

    func testNothingIsDecidedUntilTheHostChoosesWhenThereIsNoCommonDay() {
        var l = lammah(candidates: [1, 2, 3, 4], answers: ["a": times([1, 2]), "b": times([2, 4]), "c": times([1, 3])])
        XCTAssertTrue(l.needsHostDayDecision)
        l.applyDatePlan()
        XCTAssertEqual(l.stage, .collectingAvailability)
    }

    func testAddedDaysNeedEveryonesAnswerAgain() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1]), "b": times([2])])
        l.staleAvailabilityIds = ["b"]
        XCTAssertFalse(l.hasSharedAvailability("b"))
        XCTAssertEqual(l.waitingForAvailability, ["b"])
        XCTAssertFalse(l.needsHostDayDecision)
    }

    func testOneDayEveryoneIsFreeAtDifferentTimesIsTheHostsDecision() {
        let l = lammah(candidates: [1, 2], answers: ["a": times([1], [.morning]), "b": times([1], [.isha]),
                                                     "c": times([1, 2], [.morning, .isha])])
        // Everyone is free on day 1 but no time works for all, so the host decides.
        XCTAssertEqual(l.datePlan, .timeClash(day(1)))
        XCTAssertTrue(l.needsHostDayDecision)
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

    func testADrawWaitsForTheHost() {
        var l = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2, 3]), "b": times([2, 3])])
        l.applyDatePlan()
        XCTAssertEqual(l.stage, .collectingAvailability)
        XCTAssertEqual(l.availabilityDrawDays, [day(2), day(3)])
    }

    func testATieEveryoneIsFreeOn() {
        let l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([1, 2])])
        XCTAssertTrue(l.everyoneIsFree(onAll: l.availabilityDrawDays))
        XCTAssertTrue(l.membersWithNone(of: l.availabilityDrawDays).isEmpty)
    }

    func testATieWhereEveryonePickedOneOfTheDays() {
        let l = lammah(candidates: [1, 2], answers: ["a": times([1]), "b": times([2])])
        XCTAssertFalse(l.everyoneIsFree(onAll: l.availabilityDrawDays))
        XCTAssertTrue(l.membersWithNone(of: l.availabilityDrawDays).isEmpty)
    }

    func testATieSomeonePickedNoneOf() {
        let l = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2]), "b": times([1, 2]), "c": times([3])])
        XCTAssertEqual(l.availabilityDrawDays, [day(1), day(2)])
        XCTAssertEqual(l.membersWithNone(of: l.availabilityDrawDays), ["c"])
    }

    func testVotingForAnUnsuitableDayMeansNoStayOrLeaveMessage() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([2]), "b": times([1])])
        l.stage = .dateVote
        l.dateVotes = ["a": day(2), "b": day(2)]
        l.confirmDay(day(2))
        XCTAssertTrue(l.dayDoesNotSuit("b", day(2)))
        XCTAssertFalse(l.needsDateFitAnswer("b"))
    }

    func testRemovingTheOnlyPersonWaitedForSelectsTheAgreedDay() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([2]), "b": times([2])])
        l.participantIds.append("c")
        l.removePerson("c")
        l.applyDatePlan()
        XCTAssertEqual(l.confirmedDate, day(2))
    }

    func testOnePersonWithDifferentDaysLeavesATieForTheHost() {
        let l = lammah(candidates: [1, 2, 3], answers: ["a": times([1, 2]), "b": times([1, 2]), "c": times([3])])
        XCTAssertTrue(l.needsHostDayDecision)
        XCTAssertEqual(l.availabilityDrawDays, [day(1), day(2)])
        XCTAssertFalse(l.everyoneIsFree(onAll: l.availabilityDrawDays))
    }

    // MARK: - "Not sure yet"

    func testSomeoneNotSureIsNeitherWaitedForNorCounted() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([2]), "b": times([2]), "c": []])
        l.skippedIds = ["c"]
        XCTAssertTrue(l.waitingForAvailability.isEmpty)
        XCTAssertEqual(l.datePlan, .confirm(day(2)))
        XCTAssertFalse(l.votingMemberIds.contains("c"))
        l.applyDatePlan()
        XCTAssertEqual(l.confirmedDate, day(2))
        XCTAssertFalse(l.needsDateFitAnswer("c"))
    }

    // MARK: - Voting on the time

    private func timeVote(votes: [String: DayPart], people: [String]) -> Lammah {
        var answers: [String: [DayTimes]] = [:]
        for person in people { answers[person] = times([1], [.morning]) }
        answers[people[0]] = times([1], [.morning, .isha])
        var l = lammah(candidates: [1], answers: answers)
        l.stage = .dateVote
        l.timeVoteDay = day(1)
        l.timeVotes = votes.mapValues(\.rawValue)
        return l
    }

    func testTheLeadingTimeIsSelectedBeforeAVoteThatCouldTie() {
        var l = timeVote(votes: ["a": .morning, "b": .morning, "c": .isha], people: ["a", "b", "c", "d"])
        l.settleDateVote()
        XCTAssertEqual(l.confirmedDate, day(1))
        XCTAssertEqual(l.confirmedParts, [.morning])
    }

    func testOnlyTheTimesPeopleAddedAreOptions() {
        var answers: [String: [DayTimes]] = [:]
        for person in ["a", "b", "c", "d", "e"] { answers[person] = times([1], DayPart.allCases) }
        answers["f"] = times([1], [.asr])
        answers["g"] = times([1], [.isha])
        var l = lammah(candidates: [1], answers: answers)
        l.stage = .dateVote
        l.timeVoteDay = day(1)
        XCTAssertEqual(l.timeOptions, [.asr, .isha])
    }

    func testTheLastVoterCannotTieTheTime() {
        let l = timeVote(votes: ["a": .morning], people: ["a", "b"])
        XCTAssertTrue(l.wouldCauseTimeTie("b", voting: .isha))
        XCTAssertFalse(l.wouldCauseTimeTie("b", voting: .morning))
    }

    // MARK: - The host adds days

    func testRemovingADayTakesItOffEveryonesPicks() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([2])])
        XCTAssertEqual(l.removeDays([day(2)]).sorted(), ["a", "b"])
        XCTAssertEqual(l.candidateDates, [day(1)])
        XCTAssertEqual(l.availableMembers(on: day(1)), ["a"])
        XCTAssertTrue(l.hasSharedAvailability("a"))
        XCTAssertFalse(l.hasSharedAvailability("b"))
    }

    func testAddedDaysKeepEarlierAnswersAndAskMembersToLookAgain() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1])])
        l.addDays(times([2, 1]))
        XCTAssertEqual(l.candidateDates, [day(1), day(2)])
        XCTAssertEqual(l.availability["b"], times([1]))
        XCTAssertEqual(l.availability["a"], times([1])) // the host picks new days with "Change my picks"
        XCTAssertEqual(l.waitingForAvailability, ["b"])
        XCTAssertEqual(l.addedDays, [day(2)])
    }

    // MARK: - Children

    func testEveryoneInTheLammahIsCountedAsComing() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1])])
        l.childrenCount = ["b": 2]
        XCTAssertEqual(l.attendingIds, ["a", "b"])
        XCTAssertEqual(l.childrenComing, 2)
    }

    func testTheHostSetsTheChildAgeWithAWeightedSplitOnly() throws {
        var l = lammah(candidates: [1], answers: ["a": times([1])])
        XCTAssertEqual(l.childAgeLimit, 12)
        var cost = VenueCost(price: Money(fils: 1000), split: .weighted, childAgeLimit: 5)
        l.venues = [Venue(id: "v1", name: "Farm", suggestedBy: "a", cost: cost)]
        l.confirmedVenueId = "v1"
        XCTAssertEqual(l.childAgeLimit, 5)
        XCTAssertEqual(cost.splitText, "Children under 5 pay half")
        cost.split = .equal
        l.venues[0].cost = cost
        XCTAssertEqual(l.childAgeLimit, 12)
        // A place saved before the host could choose the age still opens, with 12.
        cost.split = .weighted
        cost.childAgeLimit = nil
        let old = try JSONDecoder().decode(VenueCost.self, from: JSONEncoder().encode(cost))
        XCTAssertNil(old.childAgeLimit)
        XCTAssertEqual(old.splitText, "Children under 12 pay half")
    }

    // MARK: - The last vote

    private func voting(_ candidates: [Int], _ votes: [String: Int], people: [String]) -> Lammah {
        var l = lammah(candidates: candidates, answers: ["a": times(candidates)])
        l.participantIds = people
        l.stage = .dateVote
        l.dateVotes = votes.mapValues(day)
        return l
    }

    func testTheLastVoterCannotCauseATie() {
        let l = voting([1, 2], ["a": 1, "b": 1, "c": 2], people: ["a", "b", "c", "d"])
        XCTAssertTrue(l.wouldCauseTie("d", voting: day(2)))
        XCTAssertFalse(l.wouldCauseTie("d", voting: day(1)))
    }

    func testWithThreeOptionsOnlyAChoiceThatLeavesATieIsBlocked() {
        let l = voting([1, 2, 3], ["a": 1, "b": 2], people: ["a", "b", "c"])
        XCTAssertTrue(l.wouldCauseTie("c", voting: day(3)))
        XCTAssertFalse(l.wouldCauseTie("c", voting: day(1)))
        XCTAssertFalse(l.wouldCauseTie("c", voting: day(2)))
    }

    func testSomeoneWhoIsNotLastIsNotBlocked() {
        let l = voting([1, 2], ["a": 1], people: ["a", "b", "c"])
        XCTAssertFalse(l.wouldCauseTie("b", voting: day(2)))
    }

    func testTheLeadingDayIsSelectedBeforeAVoteThatCouldTie() {
        var l = voting([1, 2], ["a": 1, "b": 1, "c": 2], people: ["a", "b", "c", "d"])
        XCTAssertEqual(l.daySelectedBeforeLastVote, day(1))
        l.settleDateVote()
        XCTAssertEqual(l.confirmedDate, day(1))
    }

    func testTheLastPersonStillVotesWhenTheyCannotCauseATie() {
        let ahead = voting([1, 2], ["a": 1, "b": 1], people: ["a", "b", "c"])
        XCTAssertNil(ahead.daySelectedBeforeLastVote)
        let level = voting([1, 2], ["a": 1, "b": 2], people: ["a", "b", "c"])
        XCTAssertNil(level.daySelectedBeforeLastVote)
    }

    // MARK: - A day that doesn't suit

    func testADayAddedLaterIsNotCountedAsUnsuitable() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1])])
        XCTAssertFalse(l.dayDoesNotSuit("a", day(1)))
        XCTAssertTrue(l.dayDoesNotSuit("a", day(2)))
        l.rememberAskedDays()
        l.candidateDates = [day(1), day(3)]
        XCTAssertFalse(l.dayDoesNotSuit("a", day(3)))
        XCTAssertTrue(l.dayDoesNotSuit("a", day(2)))
    }

    func testApplyingAgreementConfirmsTheDayAndMovesToThePlace() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([2])])
        XCTAssertTrue(l.canSelectAgreedDate)
        l.applyDatePlan()
        XCTAssertTrue(l.dateAgreedWithoutVote)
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

    // MARK: - Never leaving someone out without a decision

    func testTheHostDecidesWhenSomeoneCannotMakeAnyDay() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([2]), "c": []])
        l.unavailableIds = ["c"]
        XCTAssertTrue(l.needsHostDayDecision)
        l.applyDatePlan()
        XCTAssertEqual(l.stage, .collectingAvailability)
        l.applyDatePlan(leavingOutUnavailable: true)
        XCTAssertEqual(l.confirmedDate, day(2))
    }

    func testTheHostsTiePickIsFinalEvenWhenItLeavesSomeoneOut() {
        var l = dateVote(votes: ["a": 1, "b": 2, "c": 3])
        l.availability["c"] = times([1, 3])
        l.settleDateVote()
        XCTAssertEqual(l.membersMissing(on: day(2)), ["c"])
        l.confirmDay(day(2))
        XCTAssertEqual(l.confirmedDate, day(2))
    }

    // MARK: - A date that doesn't suit someone

    func testOnlyAMemberTheDateDoesNotSuitIsAskedToStayOrLeave() {
        var l = dateVote(votes: ["a": 2, "b": 2])
        l.availability["c"] = times([1, 3])
        l.confirmDay(day(2))
        XCTAssertTrue(l.needsDateFitAnswer("c"))
        XCTAssertFalse(l.needsDateFitAnswer("b"))
        XCTAssertFalse(l.needsDateFitAnswer(l.hostId))
        l.stayingIds = ["c"]
        XCTAssertFalse(l.needsDateFitAnswer("c"))
    }

    // MARK: - Live groups

    func testLiveGroupIsForEveryMemberAndGoesThreeDaysAfterTheLammah() {
        var l = dateVote(votes: [:])
        l.confirmDay(day(2))
        let host = l.hostId
        let member = l.memberIds.first { $0 != host } ?? ""
        XCTAssertEqual(LammahLiveGroup.groups(from: [l], userId: host, now: day(2)).first?.personIds,
                       l.memberIds.filter { $0 != host })
        XCTAssertEqual(LammahLiveGroup.groups(from: [l], userId: member, now: day(2)).first?.personIds,
                       l.memberIds.filter { $0 != member })
        // The Lammah is on day 2: still there on day 5, gone on day 6.
        XCTAssertEqual(LammahLiveGroup.groups(from: [l], userId: host, now: day(5)).count, 1)
        XCTAssertTrue(LammahLiveGroup.groups(from: [l], userId: host, now: day(6)).isEmpty)
        XCTAssertTrue(LammahLiveGroup.groups(from: [l], userId: "someone-else", now: day(2)).isEmpty)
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

    // MARK: - The host moves on without waiting

    func testMovingOnSelectsTheDayTheOthersAgreeOn() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([2]), "b": times([2])])
        l.participantIds = ["a", "b", "c", "d"]
        l.invitedIds = ["d"]
        l.moveOnWithoutWaiting()
        XCTAssertEqual(l.confirmedDate, day(2))
        XCTAssertEqual(l.stage, .venueVote)
        XCTAssertNil(l.passedOverIds, "c votes on the place like everyone else")
        XCTAssertTrue(l.askedToVoteIds.contains("c"))
    }

    func testMovingOnLeavesADrawToTheHost() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([1, 2])])
        l.participantIds = ["a", "b", "c"]
        XCTAssertFalse(l.needsHostDayDecision)
        l.moveOnWithoutWaiting()
        XCTAssertEqual(l.availabilityDrawDays, [day(1), day(2)])
        XCTAssertEqual(l.stage, .collectingAvailability)
    }

    func testMovingOnKeepsWhatSomeoneSaidBeforeDaysWereAdded() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1])])
        l.addDays(times([2]))
        l.moveOnWithoutWaiting()
        XCTAssertEqual(l.availability["b"], times([1]))
        XCTAssertEqual(l.confirmedDate, day(1))
    }

    func testAddingDaysWaitsForEveryoneAgain() {
        var l = lammah(candidates: [1, 2], answers: ["a": times([1, 2]), "b": times([1, 2])])
        l.participantIds = ["a", "b", "c"]
        l.moveOnWithoutWaiting()
        l.addDays(times([3]))
        XCTAssertTrue(l.waitingForAvailability.contains("c"))
    }

    func testMovingOnClosesTheDateVoteWithTheVotesThatAreIn() {
        var l = dateVote(votes: ["a": 2])
        l.moveOnWithoutWaiting()
        XCTAssertEqual(l.confirmedDate, day(2))
        var tied = dateVote(votes: ["a": 1, "b": 2])
        tied.moveOnWithoutWaiting()
        XCTAssertEqual(tied.stage, .dateVote)
        XCTAssertEqual(tied.dateVoteTieDays, [day(1), day(2)])
        var empty = dateVote(votes: [:])
        empty.moveOnWithoutWaiting()
        XCTAssertEqual(empty.dateVoteTieDays, [day(1), day(2), day(3)], "nobody voted: the host chooses")
    }

    func testMovingOnClosesThePlaceVoteWithTheVotesThatAreIn() {
        var l = venueVote(votes: ["a": "v1"])
        l.moveOnWithoutWaiting()
        XCTAssertEqual(l.confirmedVenueId, "v1")
        XCTAssertEqual(l.stage, .confirmed)
        var tied = venueVote(votes: ["a": "v1", "b": "v2"])
        tied.moveOnWithoutWaiting()
        XCTAssertEqual(Set(tied.venueTie.map(\.id)), ["v1", "v2"])
    }

    func testOnlyMembersWhoHaventAnsweredCanBeReminded() {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1])])
        l.participantIds += ["c", "invited"]
        l.invitedIds = ["invited"]
        XCTAssertEqual(l.reminderTopic, .availability)
        XCTAssertEqual(l.remindableIds, ["c"], "not the host, who answered, or who hasn't joined")
        let first = l.reminderKey
        l.stage = .confirmed
        l.attendance = ["c": true]
        XCTAssertEqual(l.reminderTopic, .attendance)
        XCTAssertEqual(l.remindableIds, ["b"])
        XCTAssertNotEqual(l.reminderKey, first, "the next step can be reminded at once")
        l.finalisedAt = .now
        XCTAssertNil(l.reminderTopic)
        XCTAssertTrue(l.remindableIds.isEmpty)
    }

    func testTheNewHostGetsABanner() {
        let note = AppNotification(id: "n", kind: .general, module: .lammah, title: "You're now the host of Farm",
                                   body: "", groupId: "l1", referenceId: DeviceNotificationContent.newLammahHost,
                                   fromUserId: "a", event: nil)
        XCTAssertEqual(DeviceNotificationContent.make(for: note)?.body, "You're now the host of Farm")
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

    // MARK: - Date vote settles by itself

    private func dateVote(votes: [String: Int], candidates: [Int] = [1, 2, 3]) -> Lammah {
        var l = lammah(candidates: candidates,
                       answers: ["a": times(candidates), "b": times(candidates), "c": times(candidates)])
        l.stage = .dateVote
        l.dateVotes = votes.mapValues(day)
        return l
    }

    func testClearWinnerIsConfirmedByTheAppAndMovesToThePlace() {
        var l = dateVote(votes: ["a": 2, "b": 2, "c": 3])
        l.settleDateVote()
        XCTAssertEqual(l.confirmedDate, day(2))
        XCTAssertEqual(l.stage, .venueVote)
        XCTAssertTrue(l.dateVoteTieDays.isEmpty)
    }

    func testTieClosesTheVoteButLeavesTheChoiceToTheHost() {
        var l = dateVote(votes: ["a": 1, "b": 2, "c": 3])
        l.settleDateVote()
        XCTAssertNil(l.confirmedDate)
        XCTAssertEqual(l.stage, .dateVote)
        XCTAssertEqual(l.dateVoteTieDays, [day(1), day(2), day(3)])
    }

    func testNothingIsDecidedWhileSomeoneHasNotVoted() {
        var l = dateVote(votes: ["a": 2, "b": 2])
        l.settleDateVote()
        XCTAssertNil(l.confirmedDate)
        XCTAssertFalse(l.isDateVoteClosed)
        XCTAssertTrue(l.dateVoteTieDays.isEmpty)
    }

    func testNothingIsDecidedWhileSomeoneInvitedHasNotJoined() {
        // Place first: the host votes while the invited people haven't accepted yet.
        var l = dateVote(votes: ["a": 2])
        l.participantIds = ["a", "b", "c"]
        l.invitedIds = ["b", "c"]
        l.settleDateVote()
        XCTAssertNil(l.confirmedDate)
        XCTAssertEqual(l.stage, .dateVote)
    }

    func testTheLeadingPlaceIsSelectedBeforeAVoteThatCouldTie() {
        var l = venueVote(votes: ["a": "v1", "b": "v1", "c": "v2"])
        XCTAssertEqual(l.venueSelectedBeforeLastVote, "v1")
        l.settleVenueVote()
        XCTAssertEqual(l.confirmedVenueId, "v1")
    }

    func testTheLastVoterCannotTieThePlaces() {
        let l = venueVote(votes: ["a": "v1", "b": "v2", "c": "v3"])
        XCTAssertFalse(l.wouldCauseVenueTie("d", voting: "v1"))
        XCTAssertNil(l.venueSelectedBeforeLastVote)
        let leading = venueVote(votes: ["a": "v1", "b": "v1", "c": "v2"])
        XCTAssertTrue(leading.wouldCauseVenueTie("d", voting: "v2"))
    }

    func testTheLastAnswerCannotBeNoPreferenceWhenThatLeavesATie() {
        var l = venueVote(votes: [:])
        l.venueSkippedIds = ["a", "b", "c"]
        XCTAssertTrue(l.wouldCauseVenueTie("d", voting: nil))
        XCTAssertFalse(l.wouldCauseVenueTie("d", voting: "v1"))
    }

    func testSomeoneNotSureIsNotAskedToVoteOnThePlace() {
        var l = venueVote(votes: ["a": "v1", "b": "v1", "c": "v1"])
        l.skippedIds = ["d"]
        XCTAssertEqual(l.askedToVoteIds, ["a", "b", "c"])
        XCTAssertTrue(l.waitingForVenueVote.isEmpty)
    }

    func testSomeoneWithNoPreferenceIsNotWaitedFor() {
        var l = venueVote(votes: ["a": "v1", "b": "v1", "c": "v1"])
        l.venueSkippedIds = ["d"]
        XCTAssertTrue(l.waitingForVenueVote.isEmpty)
        l.settleVenueVote()
        XCTAssertEqual(l.confirmedVenueId, "v1")
    }

    func testPlaceVoteWithAClearWinnerIsConfirmedByTheApp() {
        var l = venueVote(votes: ["a": "v1", "b": "v1", "c": "v1", "d": "v2"])
        l.settleVenueVote()
        XCTAssertEqual(l.confirmedVenueId, "v1")
        XCTAssertEqual(l.stage, .confirmed)
    }

    func testPlaceVoteTieIsLeftToTheHost() {
        var l = venueVote(votes: ["a": "v1", "b": "v1", "c": "v2", "d": "v2"])
        l.settleVenueVote()
        XCTAssertNil(l.confirmedVenueId)
        XCTAssertEqual(l.stage, .venueVote)
    }

    // MARK: - When a Lammah counts as completed

    private func confirmed(on date: Date, parts: [DayPart] = [.asr]) -> Lammah {
        var l = lammah(candidates: [1], answers: ["a": times([1]), "b": times([1])])
        l.stage = .confirmed
        l.confirmedDate = date
        l.confirmedParts = parts
        return l
    }

    private func year(_ number: Int) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: number, month: 1, day: 1)) ?? BenahTime.today
    }

    func testALammahIsUpcomingOnceTheDateAndPlaceAreDecided() {
        var future = confirmed(on: year(2099))
        future.stage = .venueVote // the date is set, the place isn't
        XCTAssertEqual(future.listGroup(for: "a"), .planning)
        future.stage = .confirmed
        XCTAssertEqual(future.listGroup(for: "a"), .upcoming)
        XCTAssertEqual(future.stageText, "Confirming")
        future.finalisedAt = .now
        XCTAssertEqual(future.listGroup(for: "a"), .upcoming)
        XCTAssertFalse(future.isOver)
        XCTAssertEqual(future.stageText, "Fully confirmed")

        let past = confirmed(on: year(2020))
        XCTAssertEqual(past.listGroup(for: "a"), .completed)
        XCTAssertTrue(past.isOver)
        XCTAssertEqual(past.stageText, "Completed")
    }

    func testAMarkedCompletedLammahIsStillUpcomingBeforeItsDate() {
        var l = confirmed(on: year(2099))
        l.stage = .completed
        XCTAssertEqual(l.listGroup(for: "a"), .upcoming)
    }

    func testItEndsAtTheEndOfTheLastConfirmedPart() {
        let l = confirmed(on: day(5), parts: [.maghrib, .isha])
        XCTAssertEqual(l.endsAt, BenahTime.calendar.date(byAdding: .hour, value: 23, to: day(5)))
        XCTAssertFalse(l.hasEnded(at: BenahTime.calendar.date(byAdding: .hour, value: 22, to: day(5)) ?? .now))
        XCTAssertTrue(l.hasEnded(at: BenahTime.calendar.date(byAdding: .hour, value: 23, to: day(5)) ?? .now))
    }

    // MARK: - Shares

    func testSharesShowOnlyAfterTheHostConfirmedEverythingAndEveryoneAnswered() {
        var l = confirmed(on: year(2099))
        XCTAssertFalse(l.sharesVisible)                     // nobody answered, host hasn't confirmed
        l.attendance = ["a": true, "b": false]
        XCTAssertTrue(l.everyoneAnsweredAttendance)
        XCTAssertFalse(l.sharesVisible)                     // everyone answered, host hasn't confirmed
        l.finalisedAt = .now
        XCTAssertTrue(l.sharesVisible)
        l.attendance = ["a": true]
        XCTAssertTrue(l.sharesVisible)                      // a late joiner doesn't hide them
        XCTAssertEqual(l.waitingForAttendance, ["b"])
    }

    // MARK: - Tapping a reminder

    func testAvailabilityReminderOpensUntilIHaveAnswered() {
        var l = lammah(candidates: [1], answers: ["a": times([1])])
        l.participantIds.append("b")
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .availability, me: "b"), .open)
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .availability, me: "a"), .alreadyDone(.availability))
        l.availability["b"] = []
        l.unavailableIds = ["b"] // "none of these days work" is an answer too
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .availability, me: "b"), .alreadyDone(.availability))
    }

    func testAReminderForAStepThatHasPassedSaysSo() {
        var l = lammah(candidates: [1], answers: ["a": times([1])])
        l.participantIds.append("b")
        l.stage = .confirmed
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .availability, me: "b"), .closed)
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .dateVote, me: "b"), .closed)
    }

    func testVoteReminderIsDoneOnceIHaveVoted() {
        var l = dateVote(votes: ["a": 1])
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .dateVote, me: "b"), .open)
        l.dateVotes["b"] = day(2)
        XCTAssertEqual(LammahNotificationResult.of(l, topic: .dateVote, me: "b"), .alreadyDone(.dateVote))
    }

    func testAReminderSentWithoutATopicIsRecognisedByItsText() {
        let old = AppNotification(id: "n1", kind: .reminder, module: .lammah, title: "Huda is waiting",
                                  body: "Vote on a place for Picnic.", groupId: "l1")
        XCTAssertEqual(LammahReminderTopic(old), .venueVote)
    }

    // MARK: - This week on the Lammah tab

    func testAWeekRunsFromSundayAcrossTheNewYear() {
        func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
            BenahTime.calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }
        // 31 Dec 2026 is a Thursday.
        let week = BenahTime.week(containing: date(2026, 12, 31).addingTimeInterval(15 * 3600))
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.first, date(2026, 12, 27))
        XCTAssertEqual(week.last, date(2027, 1, 2))
        XCTAssertEqual(BenahTime.week(containing: date(2027, 1, 3)).first, date(2027, 1, 3))
    }

    func testOnlyALammahWithDateAndPlaceSetIsOnMyWeek() {
        var l = lammah(candidates: [1], answers: ["a": times([1])])
        l.participantIds.append("b")
        l.invitedIds = ["b"]
        XCTAssertFalse(l.isConfirmed(for: "a"))
        l.confirmedDate = day(1)
        l.stage = .venueVote
        XCTAssertFalse(l.isConfirmed(for: "a")) // the place is still open
        l.stage = .confirmed
        XCTAssertTrue(l.isConfirmed(for: "a"))
        XCTAssertFalse(l.isConfirmed(for: "b")) // hasn't accepted yet
        XCTAssertFalse(l.isConfirmed(for: nil))
    }

    func testADaysLammahsAreListedEarliestFirst() {
        func set(_ id: String, on number: Int, _ parts: [DayPart]) -> Lammah {
            var l = lammah(candidates: [number], answers: ["a": times([number])])
            l.id = id
            l.confirmedDate = day(number)
            l.confirmedParts = parts
            return l
        }
        let all = [set("noTime", on: 1, DayPart.allCases), set("night", on: 1, [.isha]),
                   set("other", on: 2, [.asr]), set("noon", on: 1, [.dhuhr])]
        XCTAssertEqual(all.on(day(1)).map(\.id), ["noon", "night", "noTime"])
        XCTAssertTrue(all.on(day(3)).isEmpty)
    }

    // MARK: - The line under a Lammah's name on the Lammah tab

    func testTheCardSaysWhereALammahStands() {
        var l = lammah(candidates: [1], answers: ["a": times([1])])
        l.participantIds.append("b")
        XCTAssertEqual(l.homeStatus(for: "a"), "1 of 2 shared free days")

        l = dateVote(votes: ["a": 1])
        XCTAssertEqual(l.homeStatus(for: "b"), "Your vote is needed")
        XCTAssertNotEqual(l.homeStatus(for: "a"), "Your vote is needed")
    }

    func testTheCardShowsTheDayAndPlaceOnceEverythingIsSet() {
        var l = lammah(candidates: [1], answers: ["a": times([1])])
        l.stage = .confirmed
        l.confirmedDate = day(1)
        l.confirmedParts = [.maghrib, .isha]
        XCTAssertTrue(l.homeStatus(for: "a").hasSuffix("0 of 1 answered about children"))
        l.finalisedAt = .now
        XCTAssertEqual(l.homeStatus(for: "a"), l.confirmedWhenText)
        l.venues = [Venue(id: "v1", name: "Family house", suggestedBy: "a")]
        l.confirmedVenueId = "v1"
        XCTAssertEqual(l.homeStatus(for: "a"), (l.confirmedWhenText ?? "") + " · Family house")
    }

    // MARK: - Joining after something was decided

    func testSomeoneJoiningLateIsToldWhatIsLeftToDo() {
        var l = lammah(candidates: [1], answers: ["a": times([1])])
        XCTAssertEqual(l.nextStepAfterJoining, "You'll pick the days you're free.")
        l.stage = .venueVote
        l.venueVoteOpen = true
        XCTAssertEqual(l.nextStepAfterJoining, "You'll vote on the place.")
        l.stage = .confirmed
        XCTAssertEqual(l.nextStepAfterJoining, "The date and place are set. You'll only say if you're bringing children.")
    }

    // MARK: - Which month the calendar opens on

    func testOnTheLastDayOfAMonthTheCalendarOpensOnTheNext() {
        func month(after date: Date) -> Int { BenahTime.calendar.component(.month, from: BenahTime.dayAfter(date)) }
        XCTAssertEqual(month(after: day(30)), 1)
        XCTAssertEqual(month(after: day(31)), 2)
        // The last evening of the year goes on to January.
        let lastEvening = BenahTime.calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23)) ?? .now
        XCTAssertEqual(BenahTime.dayAfter(lastEvening), day(1))
    }

    // MARK: - Invite limits

    func testALammahIsForThreeToFiftyPeopleWithTheHost() {
        XCTAssertEqual(LammahRules.minPeople, 3)
        XCTAssertEqual(LammahRules.maxPeople, 50)
        XCTAssertEqual(LammahRules.minInvites, 2)
        XCTAssertEqual(LammahRules.maxInvites, 49)
    }
}
