// LammahPlanning.swift
// Plain helpers that read a Lammah: who has answered, which day is winning, what each
// person owes. No screens and no saving here, so they are easy to test and every screen
// agrees. The saving lives in LammahService+Planning.swift.

import Foundation

/// What happens with everyone's free days (see `Lammah.datePlan`).
enum DatePlan: Equatable, Sendable {
    /// Nobody is free on any day yet.
    case noDays
    /// One day suits everyone: it is picked without a vote.
    case confirm(Date)
    /// Two or more days were picked by the same, highest number of people: the host decides.
    case draw([Date])
    /// No day suits everyone, and this one was picked most: the host goes with it or changes
    /// the dates.
    case noCommonDay(Date)
    /// Everyone is free on the day picked most, but no time works for all of them: the host
    /// selects it anyway, edits it or chooses new dates.
    case timeClash(Date)
}

/// One day on the date vote, with who chose it.
struct DateVoteOption: Identifiable, Hashable, Sendable {
    var day: Date
    var voterIds: [String]
    var id: Date { day }
    var votes: Int { voterIds.count }
}

extension Lammah {
    // MARK: Optional fields, read as plain values

    var isDateVoteClosed: Bool { dateVoteClosed ?? false }
    var isVenueVoteOpen: Bool { venueVoteOpen ?? false }
    var unavailable: [String] { unavailableIds ?? [] }
    var skipped: [String] { skippedIds ?? [] }
    var venueSkipped: [String] { venueSkippedIds ?? [] }
    var passedOver: [String] { passedOverIds ?? [] }
    /// Members who take part in votes. "Not sure yet" people only wait to hear what was decided.
    var askedToVoteIds: [String] { memberIds.filter { !skipped.contains($0) } }
    /// Picked a place, or said they have no preference.
    func hasVotedOnVenue(_ userId: String) -> Bool { venueVotes[userId] != nil || venueSkipped.contains(userId) }
    /// Invited people the group is still waiting for before anything is decided.
    var awaitedInvitedIds: [String] { goingWithoutInvited == true ? [] : invitedIds }

    // MARK: Draws, the last vote and days that don't suit someone

    /// The days tied on the calendar once everyone has answered. Empty when there's no draw.
    var availabilityDrawDays: [Date] {
        guard needsHostDayDecision, case .draw(let days) = datePlan else { return [] }
        return days
    }

    /// The days the host is deciding between: a draw on the calendar, or a tied vote.
    var tiedDates: [Date] {
        switch stage {
        case .collectingAvailability: availabilityDrawDays
        case .dateVote: dateVoteTieDays
        default: []
        }
    }

    /// Every member (the host included) is free on every one of these days.
    func everyoneIsFree(onAll days: [Date]) -> Bool {
        let counted = memberIds.filter { !isLeftOutOfDates($0) && !skipped.contains($0) }
        return days.allSatisfy { Set(counted).isSubset(of: availableMembers(on: $0)) }
    }

    /// Members, without the host, who picked none of these days: asked to stay or leave when
    /// the host goes ahead with them.
    func membersWithNone(of days: [Date]) -> [String] {
        let free = Set(days.flatMap { availableMembers(on: $0) })
        return memberIds.filter { $0 != hostId && !skipped.contains($0) && !free.contains($0) }
    }

    /// Who the small numbers on the calendars count. In Place first the days are the host's
    /// own offer, so only the members' picks are counted.
    func countedPickers(on day: Date) -> [String] {
        let free = availableMembers(on: day)
        return approach == .placeFirst ? free.filter { $0 != hostId } : free
    }

    var allAskedDates: [Date] { askedDates ?? candidateDates }

    /// Call before replacing `candidateDates`.
    mutating func rememberAskedDays() {
        askedDates = Array(Set((allAskedDates + candidateDates).map(BenahTime.startOfDay))).sorted()
    }

    /// They answered about this day and didn't say they're free. A day added since then
    /// was never asked about, so it isn't counted against them.
    func dayDoesNotSuit(_ userId: String, _ day: Date) -> Bool {
        let day = BenahTime.startOfDay(day)
        guard !skipped.contains(userId), let mine = availability[userId],
              allAskedDates.map(BenahTime.startOfDay).contains(day) else { return false }
        return !mine.contains { BenahTime.startOfDay($0.day) == day && !$0.parts.isEmpty }
    }

    /// Everyone else has voted and only this person is left.
    func isLastDateVoter(_ userId: String) -> Bool {
        stage == .dateVote && !isDateVoteClosed && awaitedInvitedIds.isEmpty && waitingForDateVote == [userId]
    }

    /// Voting for `day` would be the last vote and leave two or more days level.
    func wouldCauseTie(_ userId: String, voting day: Date) -> Bool {
        guard isLastDateVoter(userId) else { return false }
        var after = self
        after.dateVotes[userId] = BenahTime.startOfDay(day)
        let options = after.dateVoteOptions
        guard let top = options.first?.votes else { return false }
        return options.filter { $0.votes == top }.count > 1
    }

    /// The day in the lead when one person is left to vote and their vote could level it.
    /// It is selected before they vote, so there is no tie. Nil in every other case.
    var daySelectedBeforeLastVote: Date? {
        guard stage == .dateVote, !isDateVoteClosed, awaitedInvitedIds.isEmpty,
              waitingForDateVote.count == 1, let last = waitingForDateVote.first else { return nil }
        var without = self
        without.dateVotes[last] = nil
        let options = without.dateVoteOptions
        guard options.count > 1, options[0].votes > 0, options[0].votes - options[1].votes == 1 else { return nil }
        return options[0].day
    }

    // MARK: Voting on the time (everyone is free that day, at different times)

    /// The times people actually added for the day being sorted out. Someone who added no time
    /// is free all the time, so they don't add options.
    var timeOptions: [DayPart] {
        guard let day = timeVoteDay ?? timeClashDay else { return [] }
        let offered = Set(offeredParts(on: day))
        let picks = availableMembers(on: day).map { id -> Set<DayPart> in
            let mine = (availability[id] ?? []).first { BenahTime.startOfDay($0.day) == BenahTime.startOfDay(day) }
            return Set(mine?.parts ?? []).intersection(offered)
        }
        let added = picks.filter { $0 != offered }
        return (added.isEmpty ? offered : added.reduce(into: Set<DayPart>()) { $0.formUnion($1) }).sorted()
    }

    /// The day the host has to sort out the time for, while free days are being collected.
    var timeClashDay: Date? {
        guard stage == .collectingAvailability, needsHostDayDecision, case .timeClash(let day) = datePlan else { return nil }
        return day
    }

    func timeVoters(_ part: DayPart) -> [String] {
        (timeVotes ?? [:]).filter { $0.value == part.rawValue }.map(\.key).sorted()
    }

    /// The times with the most votes, leaving out `userId`'s. One entry = a clear lead.
    private func leadingTimes(without userId: String? = nil) -> (parts: [DayPart], lead: Int) {
        let counts = timeOptions.map { part in (part, timeVoters(part).filter { $0 != userId }.count) }
            .sorted { $0.1 > $1.1 }
        guard let top = counts.first?.1, top > 0 else { return ([], 0) }
        let second = counts.count > 1 ? counts[1].1 : 0
        return (counts.filter { $0.1 == top }.map(\.0), top - second)
    }

    /// The tied times once voting is closed. The host then chooses.
    var timeVoteTie: [DayPart] {
        guard timeVoteDay != nil, isDateVoteClosed else { return [] }
        let leaders = leadingTimes().parts
        // Closed before anyone voted: every time is level.
        if leaders.isEmpty { return timeOptions }
        return leaders.count > 1 ? leaders.sorted() : []
    }

    /// My vote would be the last and leave two or more times level.
    func wouldCauseTimeTie(_ userId: String, voting part: DayPart) -> Bool {
        guard stage == .dateVote, timeVoteDay != nil, !isDateVoteClosed, awaitedInvitedIds.isEmpty,
              waitingForDateVote == [userId] else { return false }
        var after = self
        after.timeVotes = (timeVotes ?? [:]).merging([userId: part.rawValue]) { _, new in new }
        return after.leadingTimes().parts.count > 1
    }

    /// As with days: the leading time is selected before a last vote that could level it, and
    /// a clear winner is selected once everyone has voted. A tie is left to the host.
    mutating func settleTimeVote() {
        guard stage == .dateVote, !isDateVoteClosed, let day = timeVoteDay, awaitedInvitedIds.isEmpty else { return }
        let waiting = waitingForDateVote
        if waiting.count == 1 {
            let before = leadingTimes(without: waiting.first)
            if before.parts.count == 1, before.lead == 1 {
                confirmDay(day, parts: before.parts)
                return
            }
        }
        guard waiting.isEmpty, !dateVoterIds.isEmpty else { return }
        dateVoteClosed = true
        let leaders = leadingTimes().parts
        if leaders.count == 1 { confirmDay(day, parts: leaders) }
    }

    // MARK: The host adds days

    /// Adds days to the ones offered. Nothing already offered or answered is changed, and
    /// everyone who had answered is asked to look again.
    mutating func addDays(_ days: [DayTimes]) {
        let existing = Set(candidateDates.map(BenahTime.startOfDay))
        let added = days.map { DayTimes(day: BenahTime.startOfDay($0.day), parts: $0.parts.sorted()) }
            .filter { !existing.contains($0.day) && !$0.parts.isEmpty }
        guard !added.isEmpty else { return }
        let newDays = added.map(\.day)
        candidateDates = (candidateDates + newDays).sorted()
        placeTimes = (placeTimes + added).sorted { $0.day < $1.day }
        if let asked = askedDates { askedDates = Array(Set(asked + newDays)).sorted() }
        // Place first: the host offers only days that suit them, so they're free on new ones.
        if approach == .placeFirst {
            availability[hostId] = ((availability[hostId] ?? []) + added).sorted { $0.day < $1.day }
        }
        let again = memberIds.filter { $0 != hostId && availability[$0] != nil }
        unavailableIds?.removeAll { again.contains($0) }
        skippedIds?.removeAll { again.contains($0) }
        staleAvailabilityIds = again.isEmpty ? nil : again
        addedDays = Array(Set((addedDays ?? []) + newDays)).sorted()
        movedOnWithoutIds = nil
        passedOverIds = nil
    }

    /// Takes days off the ones offered, along with anyone's pick of them. Someone left with no
    /// day at all is asked to pick again. Returns the people who had picked one of those days.
    @discardableResult
    mutating func removeDays(_ days: [Date]) -> [String] {
        let gone = Set(days.map(BenahTime.startOfDay))
        func isGone(_ day: Date) -> Bool { gone.contains(BenahTime.startOfDay(day)) }
        guard !gone.isEmpty else { return [] }
        let affected = memberIds.filter { id in (availability[id] ?? []).contains { isGone($0.day) } }
        for id in affected {
            availability[id]?.removeAll { isGone($0.day) }
            // A place-first host is never asked for free days.
            if approach == .placeFirst && id == hostId { continue }
            if availability[id]?.isEmpty == true && !(staleAvailabilityIds ?? []).contains(id) {
                staleAvailabilityIds = (staleAvailabilityIds ?? []) + [id]
            }
        }
        candidateDates.removeAll(where: isGone)
        placeTimes.removeAll { isGone($0.day) }
        askedDates?.removeAll(where: isGone)
        addedDays?.removeAll(where: isGone)
        movedOnWithoutIds = nil
        passedOverIds?.removeAll { affected.contains($0) }
        return affected
    }

    // MARK: Choosing again after a tie

    /// Asked to choose again and not done yet. Nothing is decided while there are any.
    var pendingRevoteIds: [String] { revoteIds ?? [] }

    func needsRevote(_ userId: String) -> Bool { pendingRevoteIds.contains(userId) }

    /// Members who voted for a day outside the tie, when the host hasn't asked them yet.
    var dateTieOutsiders: [String] {
        let tie = Set(dateVoteTieDays.map(BenahTime.startOfDay))
        guard revoteIds == nil, !tie.isEmpty else { return [] }
        return memberIds.filter { id in
            guard id != hostId, let vote = dateVotes[id] else { return false }
            return !tie.contains(BenahTime.startOfDay(vote))
        }
    }

    /// The same for places.
    var venueTieOutsiders: [String] {
        let tie = Set(venueTie.map(\.id))
        guard revoteIds == nil, !tie.isEmpty else { return [] }
        return memberIds.filter { id in
            guard id != hostId, let vote = venueVotes[id] else { return false }
            return !tie.contains(vote)
        }
    }

    /// The members who suggested any of these places, each once. People who have left aren't told.
    func membersWhoSuggested(_ places: [Venue], except userId: String) -> [String] {
        memberIds.filter { id in id != userId && places.contains { $0.suggestedBy == id } }
    }

    /// Takes a place off the vote. Other votes stay; whoever had picked it has to vote again.
    /// Returns those people.
    @discardableResult
    mutating func removeVenueKeepingVotes(_ venueId: String) -> [String] {
        let affected = memberIds.filter { venueVotes[$0] == venueId }
        venues.removeAll { $0.id == venueId }
        venueVotes = venueVotes.filter { $0.value != venueId }
        // While people are choosing again between tied places, keep that going if there is
        // still a choice to make.
        if let tiedIds = revoteVenueIds {
            let left = tiedIds.filter { $0 != venueId }
            if left.count < 2 {
                clearRevote()
            } else {
                revoteVenueIds = left
                let pending = pendingRevoteIds
                revoteIds = pending + affected.filter { !pending.contains($0) }
            }
        }
        return affected
    }

    /// A new vote (or a new step) starts clean.
    mutating func clearRevote() {
        revoteIds = nil
        revoteDays = nil
        revoteVenueIds = nil
        passedOverIds = nil
    }

    // MARK: The host moves on without waiting

    /// Goes on with the answers that are in. Whoever hasn't answered isn't waited for in this
    /// step, but takes part in the next one. What follows is the same as when everyone has
    /// answered: a clear result is selected, anything else is the host's decision.
    mutating func moveOnWithoutWaiting() {
        if !invitedIds.isEmpty { goingWithoutInvited = true }
        var passed = passedOver
        switch stage {
        case .collectingAvailability:
            let offered = Set(candidateDates.map(BenahTime.startOfDay))
            for id in waitingForAvailability {
                // Asked to look again after the days changed: what they said before still counts.
                let earlier = (availability[id] ?? [])
                    .map { DayTimes(day: BenahTime.startOfDay($0.day),
                                    parts: Set($0.parts).intersection(offeredParts(on: $0.day)).sorted()) }
                    .filter { offered.contains($0.day) && !$0.parts.isEmpty }
                if earlier.isEmpty {
                    passed.append(id)
                } else {
                    availability[id] = earlier
                    staleAvailabilityIds?.removeAll { $0 == id }
                }
            }
            passedOverIds = passed.isEmpty ? nil : passed
            applyDatePlan()
        case .dateVote:
            passed += waitingForDateVote
            if !pendingRevoteIds.isEmpty { revoteIds = [] }
            passedOverIds = passed.isEmpty ? nil : passed
            settleDateVote()
        case .venueVote:
            passed += waitingForVenueVote
            if !pendingRevoteIds.isEmpty { revoteIds = [] }
            passedOverIds = passed.isEmpty ? nil : passed
            settleVenueVote()
        case .confirmed, .completed:
            break
        }
    }

    // MARK: People

    /// The text the host shares so someone can join with the code.
    var joinShareText: String {
        "Join my Lammah \"\(title)\" on Benah: open the Lammah tab, tap + then Join with a code, and enter \(joinCode)"
    }

    /// Everyone who has accepted (the host included), in the order they were added.
    var memberIds: [String] { participantIds.filter { !invitedIds.contains($0) } }

    /// Members who can still vote or answer: not marked unavailable.
    var votingMemberIds: [String] { memberIds.filter { !unavailable.contains($0) && !skipped.contains($0) } }

    /// They shared their days, and haven't been asked to look again since days were added.
    func hasSharedAvailability(_ userId: String) -> Bool {
        availability[userId] != nil && !(staleAvailabilityIds ?? []).contains(userId)
    }

    /// Members who haven't shared their days yet.
    var waitingForAvailability: [String] {
        memberIds.filter { !hasSharedAvailability($0) && !unavailable.contains($0) && !passedOver.contains($0) }
    }

    /// In Place first the host votes on a date draw like everyone else, but not on the time.
    /// They still decide a tie.
    func votesOnDate(_ userId: String) -> Bool {
        !(approach == .placeFirst && timeVoteDay != nil && userId == hostId)
    }

    /// Members who take part in a date or time vote.
    var dateVoterIds: [String] { votingMemberIds.filter(votesOnDate) }

    /// Members who haven't voted on a date yet.
    var waitingForDateVote: [String] {
        dateVoterIds.filter { (!hasVotedOnDate($0) || needsRevote($0)) && !passedOver.contains($0) }
    }

    /// Voted in the date vote, or in the vote on the time when that is the one running.
    func hasVotedOnDate(_ userId: String) -> Bool {
        timeVoteDay != nil ? timeVotes?[userId] != nil : dateVotes[userId] != nil
    }

    /// Members who haven't voted on a place yet.
    var waitingForVenueVote: [String] {
        askedToVoteIds.filter { (!hasVotedOnVenue($0) || needsRevote($0)) && !passedOver.contains($0) }
    }

    var everyoneVotedOnDate: Bool { !dateVoterIds.isEmpty && waitingForDateVote.isEmpty }

    /// Everyone who is in this Lammah, accepted or still invited, without the host: the people
    /// the host waits for. (Used for "1 of 3 shared their days".)
    var everyoneCount: Int { participantIds.count }

    /// People (host not counted) who haven't shared their days and haven't said none work.
    /// Invited people who haven't joined yet are included: they haven't shared either.
    var waitingForAvailabilityIncludingInvited: [String] {
        participantIds.filter {
            $0 != hostId && !hasSharedAvailability($0) && !unavailable.contains($0) && !passedOver.contains($0)
                && !(goingWithoutInvited == true && invitedIds.contains($0))
        }
    }

    /// How many of everyone (accepted or invited) have answered: shared days or said none work.
    var answeredAvailabilityCount: Int { participantIds.filter { hasSharedAvailability($0) }.count }

    /// The place vote is open and every member has voted.
    var everyoneVotedOnVenue: Bool { isVenueVoteOpen && !memberIds.isEmpty && waitingForVenueVote.isEmpty }

    /// The places tied for the most votes once everyone has voted. Empty when voting isn't
    /// finished or there is one clear winner. The host then chooses one, or adds a new place.
    var venueTie: [Venue] {
        // As with dates, nothing is decided while someone invited hasn't joined.
        guard awaitedInvitedIds.isEmpty, pendingRevoteIds.isEmpty, everyoneVotedOnVenue else { return [] }
        let counts = venueVoteCounts
        // Everyone had no preference: every place is level, so the host chooses.
        guard let top = counts.first?.voterIds.count, top > 0 else { return venues }
        let leaders = counts.filter { $0.voterIds.count == top }
        return leaders.count > 1 ? leaders.map(\.venue) : []
    }

    /// Takes someone out of the Lammah, with everything they answered.
    mutating func removePerson(_ userId: String) {
        invitedIds.removeAll { $0 == userId }
        participantIds.removeAll { $0 == userId }
        availability[userId] = nil
        dateVotes[userId] = nil
        timeVotes?[userId] = nil
        skippedIds?.removeAll { $0 == userId }
        venueVotes[userId] = nil
        venueSkippedIds?.removeAll { $0 == userId }
        childrenCount[userId] = nil
        attendance?[userId] = nil
        unavailableIds?.removeAll { $0 == userId }
        staleAvailabilityIds?.removeAll { $0 == userId }
        stayingIds?.removeAll { $0 == userId }
        movedOnWithoutIds?.removeAll { $0 == userId }
        passedOverIds?.removeAll { $0 == userId }
        revoteIds?.removeAll { $0 == userId }
        for index in optionalCosts.indices { optionalCosts[index].optedIn.removeAll { $0 == userId } }
    }

    // MARK: Days and times

    /// The parts of `day` that were offered (place free times, or what the host offered).
    func offeredParts(on day: Date) -> [DayPart] {
        let day = BenahTime.startOfDay(day)
        return placeTimes.first { BenahTime.startOfDay($0.day) == day }?.parts.sorted() ?? DayPart.allCases
    }

    /// Members who said they are free on `day`.
    func availableMembers(on day: Date) -> [String] {
        let day = BenahTime.startOfDay(day)
        return memberIds.filter { id in
            (availability[id] ?? []).contains { BenahTime.startOfDay($0.day) == day && !$0.parts.isEmpty }
        }
    }

    /// The parts of `day` that every available member is free for. Empty when nobody is.
    func sharedParts(on day: Date) -> [DayPart] {
        let day = BenahTime.startOfDay(day)
        let lists = memberIds.compactMap { id in
            (availability[id] ?? []).first { BenahTime.startOfDay($0.day) == day }?.parts
        }.filter { !$0.isEmpty }
        guard let first = lists.first else { return [] }
        var common = Set(first)
        for list in lists.dropFirst() { common.formIntersection(list) }
        return common.sorted()
    }

    /// Candidate days, best first: most members free, then earliest.
    var daysByAvailability: [(day: Date, free: [String])] {
        candidateDates
            .map { (day: $0, free: availableMembers(on: $0)) }
            .sorted { $0.free.count != $1.free.count ? $0.free.count > $1.free.count : $0.day < $1.day }
    }

    /// The date was picked without a vote, because everyone who shared days is free on it.
    var dateAgreedWithoutVote: Bool {
        guard let confirmedDate, dateVotes.isEmpty, timeVotes == nil, !membersWithDays.isEmpty else { return false }
        return Set(membersWithDays).isSubset(of: availableMembers(on: confirmedDate))
    }

    /// Everyone has answered and one day suits them all, so there is nothing to vote on.
    var canSelectAgreedDate: Bool {
        guard stage == .collectingAvailability, awaitedInvitedIds.isEmpty, waitingForAvailability.isEmpty,
              unavailable.isEmpty, case .confirm = datePlan else { return false }
        return true
    }

    // MARK: Choosing the days to vote on

    /// Members whose free days count: they shared days and didn't say none work.
    var membersWithDays: [String] {
        votingMemberIds.filter { hasSharedAvailability($0) && !isLeftOutOfDates($0) && !skipped.contains($0) }
    }

    /// The host is going on without them while the day is still being decided.
    func isLeftOutOfDates(_ userId: String) -> Bool {
        stage == .collectingAvailability && (movedOnWithoutIds ?? []).contains(userId)
    }

    /// What to do with everyone's free days. There is a vote only when days are tied.
    ///   • one day was picked most and everyone is free on it → that day is picked
    ///   • one day was picked most but someone isn't free → the host goes with it or changes the dates
    ///   • several days share the highest count → a draw, the host decides
    var datePlan: DatePlan {
        let members = Set(membersWithDays)
        guard !members.isEmpty else { return .noDays }
        let counted = Set(candidateDates.map(BenahTime.startOfDay)).sorted()
            .map { (day: $0, free: availableMembers(on: $0).filter(members.contains).count) }
        guard let top = counted.map(\.free).max(), top > 0 else { return .noDays }
        let leaders = counted.filter { $0.free == top }.map(\.day)
        if leaders.count > 1 { return .draw(leaders) }
        guard top == members.count else { return .noCommonDay(leaders[0]) }
        return sharedParts(on: leaders[0]).isEmpty ? .timeClash(leaders[0]) : .confirm(leaders[0])
    }

    /// Everyone has answered, but going on would leave someone out (no day suits everyone, or
    /// somebody can't make any of them): the host decides, never the app.
    var needsHostDayDecision: Bool {
        guard stage == .collectingAvailability, awaitedInvitedIds.isEmpty, waitingForAvailability.isEmpty else { return false }
        if unavailable.contains(where: { !isLeftOutOfDates($0) }) { return true }
        switch datePlan {
        case .draw, .noCommonDay, .timeClash, .noDays: return true
        case .confirm: return false
        }
    }

    /// The most people any single day and time suits.
    var bestTimeCount: Int {
        let members = membersWithDays
        return candidateDates.flatMap { day in
            DayPart.allCases.map { part in
                members.filter { id in
                    (availability[id] ?? []).contains {
                        BenahTime.startOfDay($0.day) == BenahTime.startOfDay(day) && $0.parts.contains(part)
                    }
                }.count
            }
        }.max() ?? 0
    }

    /// No two people are free at the same date and time, so there is nothing to vote on or
    /// choose. In Place first the host's own offer doesn't count as a match.
    var nobodyMatches: Bool {
        let people = membersWithDays.filter { !(approach == .placeFirst && $0 == hostId) }
        guard people.count > 1 else { return false }
        return !candidateDates.contains { day in
            DayPart.allCases.contains { part in
                people.filter { id in
                    (availability[id] ?? []).contains {
                        BenahTime.startOfDay($0.day) == BenahTime.startOfDay(day) && $0.parts.contains(part)
                    }
                }.count > 1
            }
        }
    }

    /// What the host is told when nobody matches. Says so when everyone did agree on a date.
    var noMatchText: (title: String, message: String) {
        let agreed = candidateDates.filter { day in
            membersWithDays.allSatisfy { availableMembers(on: day).contains($0) }
        }.sorted()
        guard !agreed.isEmpty else {
            return ("No date or time matches", "No two people are free at the same date and time.")
        }
        let days = agreed.map(\.lammahShortDay).joined(separator: " and ")
        return ("The times don't match",
                "Everyone is free on \(days), but no two people are free at the same time.")
    }

    /// A big clash in the times: more than half are free on a day, but no single time suits
    /// more than half. Nothing can be chosen or voted on: the host has to edit the free days.
    /// Not when everyone is free on one day at different times: those times can be voted on.
    var hasNoWorkableTime: Bool {
        guard needsHostDayDecision else { return false }
        if nobodyMatches { return true }
        if case .timeClash = datePlan { return false }
        let members = membersWithDays
        let bestDay = candidateDates.map { day in availableMembers(on: day).filter(members.contains).count }.max() ?? 0
        return bestDay * 2 > members.count && bestTimeCount * 2 <= members.count
    }

    /// No vote with more options than voters (the votes would only spread out): the host
    /// chooses or edits the free days instead.
    var canVoteOnDraw: Bool { availabilityDrawDays.count <= dateVoterIds.count }

    var canVoteOnTime: Bool {
        // In Place first the host doesn't vote on the time.
        timeOptions.count <= votingMemberIds.filter { !(approach == .placeFirst && $0 == hostId) }.count
    }

    // MARK: A day that doesn't suit everyone (the host decides)

    /// Members (still taking part) who haven't said they are free on `day`, either when picking
    /// their days or by voting for it.
    func membersMissing(on day: Date) -> [String] {
        let voted = dateVotes.filter { BenahTime.startOfDay($0.value) == BenahTime.startOfDay(day) }.map(\.key)
        let free = Set(availableMembers(on: day) + voted)
        return votingMemberIds.filter { !free.contains($0) && !skipped.contains($0) }
    }

    /// The date that was set doesn't suit this member and they haven't seen that yet. They are
    /// only told: leaving is up to them, from the ⋯ menu. The host is never asked.
    func needsDateFitAnswer(_ userId: String) -> Bool {
        guard stage != .collectingAvailability, !isOver, memberIds.contains(userId),
              !(stayingIds ?? []).contains(userId), attendance?[userId] == nil,
              let day = confirmedDate else { return false }
        // The host decides about days, so is only told about a time that a vote settled on.
        if userId == hostId { return timeVotes != nil && timeDoesNotSuit(userId) }
        if unavailable.contains(userId) { return true }
        // Someone who never answered about days (joined later, or place first) isn't told.
        return (availability[userId] != nil && membersMissing(on: day).contains(userId))
            || timeDoesNotSuit(userId)
    }

    /// They gave their free times for this day and `part` isn't one of them.
    func timeNotGiven(_ userId: String, _ part: DayPart, on day: Date) -> Bool {
        let day = BenahTime.startOfDay(day)
        guard let mine = availability[userId]?.first(where: { BenahTime.startOfDay($0.day) == day }),
              !mine.parts.isEmpty else { return false }
        return !mine.parts.contains(part)
    }

    /// The member gave their free times for the set day and none of the set times is one of
    /// them. Voting for the set time counts as saying it works.
    func timeDoesNotSuit(_ userId: String) -> Bool {
        guard !skipped.contains(userId), let day = confirmedDate.map(BenahTime.startOfDay),
              let parts = confirmedParts, parts.isTimeSet,
              let mine = availability[userId]?.first(where: { BenahTime.startOfDay($0.day) == day }),
              !mine.parts.isEmpty else { return false }
        if let vote = timeVotes?[userId], parts.map(\.rawValue).contains(vote) { return false }
        return Set(mine.parts).isDisjoint(with: parts)
    }

    /// The days `datePlan` puts forward (one day when it is already decided).
    var suggestedVoteDays: [Date] {
        switch datePlan {
        case .noDays: []
        case .confirm(let day): [day]
        case .draw(let days): days
        case .noCommonDay(let day): [day]
        case .timeClash(let day): [day]
        }
    }

    /// The time (or times) most people picked for `day`: the time a tied day stands for. All of
    /// the offered times when nobody picked one.
    func leadingParts(on day: Date) -> [DayPart] {
        let start = BenahTime.startOfDay(day)
        let lists = availableMembers(on: day).compactMap { id in
            (availability[id] ?? []).first { BenahTime.startOfDay($0.day) == start }?.parts
        }
        let offered = offeredParts(on: day)
        let counts = offered.map { part in lists.filter { $0.contains(part) }.count }
        guard let top = counts.max(), top > 0 else { return offered }
        return zip(offered, counts).filter { $0.1 == top }.map(\.0)
    }

    /// "Thu 31 Dec · Isha", or only the day when no time was picked.
    func dayAndTime(_ day: Date) -> String {
        let parts = leadingParts(on: day)
        return parts.isTimeSet ? "\(day.lammahShortDay) · \(parts.summary)" : day.lammahShortDay
    }

    /// The day's time, when they picked other times for that day and not this one.
    func missedTime(_ userId: String, on day: Date) -> DayPart? {
        let parts = leadingParts(on: day)
        guard parts.isTimeSet, parts.allSatisfy({ timeNotGiven(userId, $0, on: day) }) else { return nil }
        return parts.first
    }

    /// Everyone is free on `day` but at different times. It's a draw when two or more times
    /// were picked most; otherwise the times are just listed.
    func timeClashText(on day: Date) -> (title: String, message: String) {
        let top = leadingParts(on: day)
        if top.count > 1 {
            let names = top.map(\.name).joined(separator: " and ")
            return ("It's a draw", "\(names) on \(day.lammahShortDay) were picked by the same number of people.")
        }
        let names = timeOptions.map(\.name).joined(separator: " and ")
        return ("The times don't match",
                "\(passedOver.isEmpty ? "Everyone" : "Everyone who answered") is free on \(day.lammahShortDay), but not at the same time: \(names).")
    }

    /// The times shown for a day on the vote.
    func voteTimes(on day: Date) -> DayTimes {
        DayTimes(day: BenahTime.startOfDay(day), parts: leadingParts(on: day))
    }

    /// Acts on `datePlan` once everyone has answered: confirms the one day everyone agrees on,
    /// otherwise the host decides. It waits while anyone is still invited (hasn't
    /// accepted yet), so nobody is left out; the host can always start the vote by hand.
    /// Returns what it did.
    @discardableResult
    mutating func applyDatePlan(leavingOutUnavailable: Bool = false) -> DatePlan {
        guard stage == .collectingAvailability, awaitedInvitedIds.isEmpty, waitingForAvailability.isEmpty,
              leavingOutUnavailable || unavailable.isEmpty else { return .noDays }
        let plan = datePlan
        switch plan {
        case .noDays, .noCommonDay, .timeClash, .draw:
            break // a draw or no common day: the host decides (see needsHostDayDecision)
        case .confirm(let day):
            confirmedDate = day
            let shared = sharedParts(on: day)
            confirmedParts = (shared.isEmpty ? offeredParts(on: day) : shared).sorted()
            dateVoteClosed = true
            passedOverIds = nil
            stage = confirmedVenueId == nil ? .venueVote : .confirmed
        }
        return plan
    }

    /// The date vote, most votes first (ties: earliest day first).
    var dateVoteOptions: [DateVoteOption] {
        candidateDates
            .map { day in
                DateVoteOption(day: day, voterIds: dateVotes.filter { BenahTime.startOfDay($0.value) == BenahTime.startOfDay(day) }
                    .map(\.key).sorted())
            }
            .sorted { $0.votes != $1.votes ? $0.votes > $1.votes : $0.day < $1.day }
    }

    /// The days tied for the most votes once voting is closed. Empty when one day clearly leads
    /// (that day is confirmed by the app), so the host only ever chooses when there is a tie.
    var dateVoteTieDays: [Date] {
        guard isDateVoteClosed else { return [] }
        let options = dateVoteOptions
        guard let top = options.first?.votes, top > 0 else {
            // Closed before anyone voted: every day is level, so the host chooses.
            return stage == .dateVote && timeVoteDay == nil ? options.map(\.day).sorted() : []
        }
        let leaders = options.filter { $0.votes == top }
        return leaders.count > 1 ? leaders.map(\.day).sorted() : []
    }

    /// Fixes the day: the times everyone shares, else the times that were offered. People first
    /// goes on to choose a place; place first (place already fixed) is fully confirmed.
    mutating func confirmDay(_ day: Date, parts: [DayPart]? = nil) {
        let day = BenahTime.startOfDay(day)
        let agreed = parts ?? sharedParts(on: day)
        clearRevote()
        confirmedDate = day
        timeVoteDay = nil
        confirmedParts = (agreed.isEmpty ? offeredParts(on: day) : agreed).sorted()
        dateVoteClosed = true
        stage = confirmedVenueId == nil ? .venueVote : .confirmed
    }

    /// Once everyone has voted the vote closes by itself, and the day with the most votes is
    /// confirmed at once. On a tie nothing is decided: the host chooses between the tied days.
    mutating func settleDateVote() {
        if timeVoteDay != nil {
            settleTimeVote()
            return
        }
        // One vote left that could level the lead: the leading day is selected now.
        if let day = daySelectedBeforeLastVote {
            confirmDay(day, parts: leadingParts(on: day))
            return
        }
        // Invited people who haven't joined yet still get to vote, so nothing is decided before they do.
        guard stage == .dateVote, awaitedInvitedIds.isEmpty, pendingRevoteIds.isEmpty, everyoneVotedOnDate else { return }
        dateVoteClosed = true
        let options = dateVoteOptions
        guard let top = options.first, top.votes > 0,
              options.filter({ $0.votes == top.votes }).count == 1 else { return }
        confirmDay(top.day, parts: leadingParts(on: top.day))
    }

    /// Same for the place vote: a clear winner is confirmed by the app, a tie is left to the host.
    mutating func settleVenueVote() {
        // As with dates: the leading place is selected before a last vote that could level it.
        if let venueId = venueSelectedBeforeLastVote {
            confirmedVenueId = venueId
            stage = .confirmed
            return
        }
        guard stage == .venueVote, awaitedInvitedIds.isEmpty, pendingRevoteIds.isEmpty, everyoneVotedOnVenue else { return }
        let counts = venueVoteCounts
        guard let top = counts.first?.voterIds.count, top > 0 else { return }
        let leaders = counts.filter { $0.voterIds.count == top }
        guard leaders.count == 1, let winner = leaders.first else { return }
        confirmedVenueId = winner.venue.id
        stage = .confirmed
    }

    /// The day with the most votes, or nil when nobody has voted.
    var leadingDate: Date? {
        guard let top = dateVoteOptions.first, top.votes > 0 else { return nil }
        return top.day
    }

    /// The confirmed day and time: "Fri 11 Dec · Maghrib + Isha".
    var confirmedWhenText: String? {
        guard let confirmedDate else { return nil }
        guard let parts = confirmedParts, parts.isTimeSet else { return confirmedDate.lammahShortDay }
        return "\(confirmedDate.lammahShortDay) · \(parts.summary)"
    }

    // MARK: Venue vote

    /// The place in the lead when one person is left to vote and their vote could level it.
    var venueSelectedBeforeLastVote: String? {
        guard stage == .venueVote, isVenueVoteOpen, awaitedInvitedIds.isEmpty, pendingRevoteIds.isEmpty,
              waitingForVenueVote.count == 1 else { return nil }
        let counts = venueVoteCounts
        guard counts.count > 1, counts[0].voterIds.count - counts[1].voterIds.count == 1 else { return nil }
        return counts[0].venue.id
    }

    /// My answer would be the last and leave two or more places level. nil = no preference.
    func wouldCauseVenueTie(_ userId: String, voting venueId: String?) -> Bool {
        guard stage == .venueVote, isVenueVoteOpen, awaitedInvitedIds.isEmpty,
              waitingForVenueVote == [userId] else { return false }
        var after = self
        after.venueVotes[userId] = venueId
        if venueId == nil { after.venueSkippedIds = venueSkipped + [userId] }
        let counts = after.venueVoteCounts
        guard let top = counts.first?.voterIds.count else { return false }
        return counts.filter { $0.voterIds.count == top }.count > 1
    }

    /// Venue votes per place, most votes first.
    var venueVoteCounts: [(venue: Venue, voterIds: [String])] {
        venues
            .map { venue in (venue: venue, voterIds: venueVotes.filter { $0.value == venue.id }.map(\.key).sorted()) }
            .sorted { $0.voterIds.count > $1.voterIds.count }
    }

    // MARK: Attendance and costs

    /// Members who haven't said yet how many children they're bringing.
    var waitingForAttendance: [String] { memberIds.filter { attendance?[$0] == nil } }

    /// Every member has answered about children.
    var everyoneAnsweredAttendance: Bool { !memberIds.isEmpty && waitingForAttendance.isEmpty }

    /// The host confirmed everything.
    var isFinalised: Bool { finalisedAt != nil }

    /// Each person's share is only shown once the host has confirmed everything. Confirming
    /// needs everyone's answer; someone who joins afterwards doesn't hide the shares again.
    var sharesVisible: Bool { isFinalised }

    // MARK: When it is over

    /// When the Lammah ends: the end of the last confirmed part of the day (all day = 11 pm).
    var endsAt: Date? {
        guard let confirmedDate else { return nil }
        let hour = confirmedParts?.map(\.endHour).max() ?? DayPart.isha.endHour
        return BenahTime.calendar.date(byAdding: .hour, value: hour, to: BenahTime.startOfDay(confirmedDate))
    }

    /// The date and time of the Lammah have passed.
    func hasEnded(at now: Date = .now) -> Bool {
        guard let endsAt else { return false }
        return now >= endsAt
    }

    /// Done: it is confirmed and its date and time are over. Until then it is "upcoming",
    /// however many people have confirmed.
    var isOver: Bool {
        if isCancelled { return true }
        guard stage == .confirmed || stage == .completed else { return false }
        if endsAt != nil { return hasEnded() }
        return stage == .completed
    }

    /// The date and place are both set and this person has joined: it belongs on their week.
    func isConfirmed(for userId: String?) -> Bool {
        guard !isCancelled, let userId, memberIds.contains(userId), confirmedDate != nil else { return false }
        return stage == .confirmed || stage == .completed
    }

    /// Everyone else left, so it closed by itself (see LammahAutoClose).
    var isClosedAlone: Bool { closedByAdminAt == nil && stage == .completed && participantIds.count == 1 }

    /// I'm the host and the only one left, and it hasn't happened or closed yet.
    func shouldCloseAlone(for userId: String) -> Bool {
        hostId == userId && participantIds == [userId] && stage != .completed && !isOver
    }

    /// Only two people are in it and it's still going: when either leaves, it closes.
    var closesWhenSomeoneLeaves: Bool { participantIds.count == 2 && stage != .completed && !isOver }

    /// An admin closed it before it happened, or everyone else left: it isn't upcoming any more.
    var isCancelled: Bool {
        if isClosedAlone { return true }
        guard let closedByAdminAt else { return false }
        return !hasEnded(at: closedByAdminAt)
    }

    /// Everyone in the Lammah is counted as coming: someone who can't make it leaves.
    var attendingIds: [String] { memberIds }

    var childrenComing: Int { attendingIds.reduce(0) { $0 + (childrenCount[$1] ?? 0) } }

    var hasCosts: Bool { confirmedVenue?.cost != nil || !optionalCosts.isEmpty }

    /// Venue price plus the shared extras (each extra's `amount` is a total for the group).
    var sharedTotal: Money {
        let venue = confirmedVenue?.cost?.price ?? .zero
        return optionalCosts.filter(\.isShared).reduce(venue) { $0 + $1.amount }
    }

    /// Who counts as a child here: younger than this. The host sets it with a weighted split.
    var childAgeLimit: Int {
        guard let cost = confirmedVenue?.cost, cost.split == .weighted else { return VenueCost.defaultChildAgeLimit }
        return cost.childAgeLimit ?? VenueCost.defaultChildAgeLimit
    }

    /// What each person attending owes. Shared costs are split by weight (equal: one share
    /// each; weighted: adult 1, child under `childAgeLimit` half). An extra that is not shared costs its
    /// `amount` to each person who opted in.
    func costShares() -> [String: Money] {
        let people = attendingIds
        guard !people.isEmpty else { return [:] }
        let weighted = confirmedVenue?.cost?.split == .weighted
        let weights: [(String, Int)] = people.map { id in
            (id, weighted ? 2 + (childrenCount[id] ?? 0) : 1)
        }
        var result = Lammah.allocate(sharedTotal, by: weights)
        for item in optionalCosts where !item.isShared {
            for id in item.optedIn where people.contains(id) { result[id, default: .zero] = result[id, default: .zero] + item.amount }
        }
        return result
    }

    /// Splits `total` by whole-number weights so the shares add up exactly. Leftover fils go
    /// to the first people in the list.
    static func allocate(_ total: Money, by weights: [(String, Int)]) -> [String: Money] {
        let sum = weights.reduce(0) { $0 + $1.1 }
        guard sum > 0 else { return [:] }
        var result: [String: Money] = [:]
        var given = 0
        for (id, weight) in weights {
            let part = total.fils * weight / sum
            result[id] = Money(fils: part)
            given += part
        }
        var left = total.fils - given
        for (id, _) in weights where left > 0 {
            result[id] = Money(fils: (result[id]?.fils ?? 0) + 1)
            left -= 1
        }
        return result
    }
}
