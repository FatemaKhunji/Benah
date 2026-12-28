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
    /// Members vote on these days.
    case vote([Date])
    /// No day suits everyone. These are the fewest days that include every member; the host
    /// chooses between adding more days and voting on these.
    case noCommonDay([Date])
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

    var allAskedDates: [Date] { askedDates ?? candidateDates }

    /// Call before replacing `candidateDates`.
    mutating func rememberAskedDays() {
        askedDates = Array(Set((allAskedDates + candidateDates).map(BenahTime.startOfDay))).sorted()
    }

    /// They answered about this day and didn't say they're free. A day added since then
    /// was never asked about, so it isn't counted against them.
    func dayDoesNotSuit(_ userId: String, _ day: Date) -> Bool {
        let day = BenahTime.startOfDay(day)
        guard let mine = availability[userId],
              allAskedDates.map(BenahTime.startOfDay).contains(day) else { return false }
        return !mine.contains { BenahTime.startOfDay($0.day) == day && !$0.parts.isEmpty }
    }

    /// Everyone else has voted and only this person is left.
    func isLastDateVoter(_ userId: String) -> Bool {
        stage == .dateVote && !isDateVoteClosed && invitedIds.isEmpty && waitingForDateVote == [userId]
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

    /// A new vote (or a new step) starts clean.
    mutating func clearRevote() {
        revoteIds = nil
        revoteDays = nil
        revoteVenueIds = nil
    }

    // MARK: People

    /// Everyone who has accepted (the host included), in the order they were added.
    var memberIds: [String] { participantIds.filter { !invitedIds.contains($0) } }

    /// Members who can still vote or answer: not marked unavailable.
    var votingMemberIds: [String] { memberIds.filter { !unavailable.contains($0) } }

    /// They shared their days, and haven't been asked to look again since days were added.
    func hasSharedAvailability(_ userId: String) -> Bool {
        availability[userId] != nil && !(staleAvailabilityIds ?? []).contains(userId)
    }

    /// Members who haven't shared their days yet.
    var waitingForAvailability: [String] {
        memberIds.filter { !hasSharedAvailability($0) && !unavailable.contains($0) }
    }

    /// Members who haven't voted on a date yet.
    var waitingForDateVote: [String] { votingMemberIds.filter { dateVotes[$0] == nil || needsRevote($0) } }

    /// Members who haven't voted on a place yet.
    var waitingForVenueVote: [String] { memberIds.filter { venueVotes[$0] == nil || needsRevote($0) } }

    var everyoneVotedOnDate: Bool { !votingMemberIds.isEmpty && waitingForDateVote.isEmpty }

    /// Everyone who is in this Lammah, accepted or still invited, without the host: the people
    /// the host waits for. (Used for "1 of 3 shared their days".)
    var everyoneCount: Int { participantIds.count }

    /// People (host not counted) who haven't shared their days and haven't said none work.
    /// Invited people who haven't joined yet are included: they haven't shared either.
    var waitingForAvailabilityIncludingInvited: [String] {
        participantIds.filter { $0 != hostId && !hasSharedAvailability($0) && !unavailable.contains($0) }
    }

    /// How many of everyone (accepted or invited) have answered: shared days or said none work.
    var answeredAvailabilityCount: Int { participantIds.filter { hasSharedAvailability($0) }.count }

    /// The place vote is open and every member has voted.
    var everyoneVotedOnVenue: Bool { isVenueVoteOpen && !memberIds.isEmpty && waitingForVenueVote.isEmpty }

    /// The places tied for the most votes once everyone has voted. Empty when voting isn't
    /// finished or there is one clear winner. The host then chooses one, or adds a new place.
    var venueTie: [Venue] {
        // As with dates, nothing is decided while someone invited hasn't joined.
        guard invitedIds.isEmpty, pendingRevoteIds.isEmpty, everyoneVotedOnVenue else { return [] }
        let counts = venueVoteCounts
        guard let top = counts.first?.voterIds.count, top > 0 else { return [] }
        let leaders = counts.filter { $0.voterIds.count == top }
        return leaders.count > 1 ? leaders.map(\.venue) : []
    }

    /// Takes someone out of the Lammah, with everything they answered.
    mutating func removePerson(_ userId: String) {
        invitedIds.removeAll { $0 == userId }
        participantIds.removeAll { $0 == userId }
        availability[userId] = nil
        dateVotes[userId] = nil
        venueVotes[userId] = nil
        childrenCount[userId] = nil
        attendance?[userId] = nil
        unavailableIds?.removeAll { $0 == userId }
        staleAvailabilityIds?.removeAll { $0 == userId }
        stayingIds?.removeAll { $0 == userId }
        movedOnWithoutIds?.removeAll { $0 == userId }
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
        guard let confirmedDate, dateVotes.isEmpty, !membersWithDays.isEmpty else { return false }
        return Set(membersWithDays).isSubset(of: availableMembers(on: confirmedDate))
    }

    /// Everyone has answered and one day suits them all, so there is nothing to vote on.
    var canSelectAgreedDate: Bool {
        guard stage == .collectingAvailability, invitedIds.isEmpty, waitingForAvailability.isEmpty,
              unavailable.isEmpty, case .confirm = datePlan else { return false }
        return true
    }

    // MARK: Choosing the days to vote on

    /// Members whose free days count: they shared days and didn't say none work.
    var membersWithDays: [String] { votingMemberIds.filter { hasSharedAvailability($0) } }

    /// What to do with everyone's free days (people first):
    ///   • exactly one day suits everyone (and they share a time) → that day is picked, no vote
    ///   • several days share the highest count → a draw, the host decides
    ///   • no day suits everyone → the host decides: add more days, or vote on the fewest days
    ///     that include every member (`fewestDaysIncludingEveryone`)
    /// e.g. A free 1,2 · B free 2,4 · C free 1,3 → days 1 and 2 include all three.
    var datePlan: DatePlan {
        let members = Set(membersWithDays)
        guard !members.isEmpty else { return .noDays }
        let days = Array(Set(candidateDates.map(BenahTime.startOfDay))).sorted()
        let counted = days.map { day -> (day: Date, free: Int, everyone: Bool) in
            let free = availableMembers(on: day).filter(members.contains).count
            // Everyone free on the day, and at least one time that works for all of them.
            return (day, free, free == members.count && !sharedParts(on: day).isEmpty)
        }
        let unanimous = counted.filter(\.everyone).map(\.day)
        if unanimous.count == 1, let only = unanimous.first { return .confirm(only) }
        if unanimous.count > 1 { return .draw(unanimous) }
        let top = counted.map(\.free).max() ?? 0
        let leaders = counted.filter { $0.free == top }.map(\.day)
        if top > 0 && leaders.count > 1 { return .draw(leaders) }
        // Everyone is free on a day but at different times: that day still goes to a vote.
        let everyoneFree = counted.filter { $0.free == members.count }.map(\.day)
        if !everyoneFree.isEmpty { return .vote(everyoneFree) }
        let fewest = fewestDaysIncludingEveryone
        return fewest.isEmpty ? .noDays : .noCommonDay(fewest)
    }

    /// The smallest set of days where every member (with days) is free on at least one of them.
    /// Among sets of the same size the one with the most free members in total wins, then the
    /// earliest days. e.g. A 1,2 · B 2,4 · C 1,3 → 1 and 2.
    var fewestDaysIncludingEveryone: [Date] {
        let members = Set(membersWithDays)
        guard !members.isEmpty else { return [] }
        let free: [(day: Date, ids: Set<String>)] = Set(candidateDates.map(BenahTime.startOfDay)).sorted()
            .map { ($0, Set(availableMembers(on: $0)).intersection(members)) }
            .filter { !$0.ids.isEmpty }
        let covered = free.reduce(into: Set<String>()) { $0.formUnion($1.ids) }
        guard covered == members else { return [] }

        // Greedy answer first: always a valid cover, and the size to beat.
        var greedy: [Int] = []
        var left = members
        while !left.isEmpty {
            guard let best = free.indices.filter({ !greedy.contains($0) })
                .max(by: { (free[$0].ids.intersection(left).count, free[$0].ids.count, -$0)
                         < (free[$1].ids.intersection(left).count, free[$1].ids.count, -$1) }) else { break }
            greedy.append(best)
            left.subtract(free[best].ids)
        }

        // Then look for something smaller, trying every set of 1, 2, … days (with a safety limit).
        var budget = 200_000
        var found: (total: Int, picked: [Int])?
        func search(from start: Int, picked: [Int], seen: Set<String>, size: Int) {
            if budget <= 0 { return }
            budget -= 1
            if picked.count == size {
                guard seen == members else { return }
                let total = picked.reduce(0) { $0 + free[$1].ids.count }
                if found == nil || total > found!.total { found = (total, picked) }
                return
            }
            guard start < free.count else { return }
            for index in start..<free.count {
                search(from: index + 1, picked: picked + [index], seen: seen.union(free[index].ids), size: size)
            }
        }
        for size in 1...max(greedy.count, 1) {
            found = nil
            search(from: 0, picked: [], seen: [], size: size)
            if budget <= 0 { break }
            if let found { return found.picked.map { free[$0].day } }
        }
        return greedy.sorted().map { free[$0].day }
    }

    /// Everyone has answered, but going on would leave someone out (no day suits everyone, or
    /// somebody can't make any of them): the host decides, never the app.
    var needsHostDayDecision: Bool {
        guard stage == .collectingAvailability, invitedIds.isEmpty, waitingForAvailability.isEmpty else { return false }
        if !unavailable.isEmpty { return true }
        switch datePlan {
        case .draw, .noCommonDay, .noDays: return true
        case .confirm, .vote: return false
        }
    }

    // MARK: A day that doesn't suit everyone (the host decides)

    /// Members (still taking part) who haven't said they are free on `day`, either when picking
    /// their days or by voting for it.
    func membersMissing(on day: Date) -> [String] {
        let voted = dateVotes.filter { BenahTime.startOfDay($0.value) == BenahTime.startOfDay(day) }.map(\.key)
        let free = Set(availableMembers(on: day) + voted)
        return votingMemberIds.filter { !free.contains($0) }
    }

    /// The host went on without this member, or the date that was set doesn't suit them, and
    /// they haven't said yet whether they stay or leave. The host is never asked.
    func needsDateFitAnswer(_ userId: String) -> Bool {
        guard stage != .collectingAvailability, !isOver, userId != hostId, memberIds.contains(userId),
              !(stayingIds ?? []).contains(userId), attendance?[userId] == nil else { return false }
        // Gone on without them: asked straight away, even while the others are still voting.
        if (movedOnWithoutIds ?? []).contains(userId) { return true }
        guard let day = confirmedDate else { return false }
        if unavailable.contains(userId) { return true }
        // Someone who joined after the date was set was never asked about days.
        let wasAsked = availability[userId] != nil || dateVotes[userId] != nil
        return wasAsked && membersMissing(on: day).contains(userId)
    }

    /// The days `datePlan` puts forward (one day when it is already decided).
    var suggestedVoteDays: [Date] {
        switch datePlan {
        case .noDays: []
        case .confirm(let day): [day]
        case .draw(let days): days
        case .vote(let days): days
        case .noCommonDay(let days): days
        }
    }

    /// The times shown for a day on the vote: the ones everyone shares, else what was offered.
    func voteTimes(on day: Date) -> DayTimes {
        let shared = sharedParts(on: day)
        return DayTimes(day: BenahTime.startOfDay(day), parts: shared.isEmpty ? offeredParts(on: day) : shared)
    }

    /// Acts on `datePlan` once everyone has answered: confirms the one day everyone agrees on,
    /// or opens the vote on the best days. It waits while anyone is still invited (hasn't
    /// accepted yet), so nobody is left out; the host can always start the vote by hand.
    /// Returns what it did.
    @discardableResult
    mutating func applyDatePlan(leavingOutUnavailable: Bool = false) -> DatePlan {
        guard stage == .collectingAvailability, invitedIds.isEmpty, waitingForAvailability.isEmpty,
              leavingOutUnavailable || unavailable.isEmpty else { return .noDays }
        let plan = datePlan
        switch plan {
        case .noDays, .noCommonDay, .draw:
            break // a draw or no common day: the host decides (see needsHostDayDecision)
        case .confirm(let day):
            confirmedDate = day
            confirmedParts = sharedParts(on: day).sorted()
            dateVoteClosed = true
            stage = confirmedVenueId == nil ? .venueVote : .confirmed
        case .vote(let days):
            placeTimes = days.map { voteTimes(on: $0) }
            rememberAskedDays()
            candidateDates = days
            dateVotes = [:]
            dateVoteClosed = nil
            stage = .dateVote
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
        guard let top = options.first?.votes, top > 0 else { return [] }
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
        confirmedParts = (agreed.isEmpty ? offeredParts(on: day) : agreed).sorted()
        dateVoteClosed = true
        stage = confirmedVenueId == nil ? .venueVote : .confirmed
    }

    /// Once everyone has voted the vote closes by itself, and the day with the most votes is
    /// confirmed at once. On a tie nothing is decided: the host chooses between the tied days.
    mutating func settleDateVote() {
        // Invited people who haven't joined yet still get to vote, so nothing is decided before they do.
        guard stage == .dateVote, invitedIds.isEmpty, pendingRevoteIds.isEmpty, everyoneVotedOnDate else { return }
        dateVoteClosed = true
        let options = dateVoteOptions
        guard let top = options.first, top.votes > 0,
              options.filter({ $0.votes == top.votes }).count == 1 else { return }
        confirmDay(top.day)
    }

    /// Same for the place vote: a clear winner is confirmed by the app, a tie is left to the host.
    mutating func settleVenueVote() {
        guard stage == .venueVote, invitedIds.isEmpty, pendingRevoteIds.isEmpty, everyoneVotedOnVenue else { return }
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

    /// The confirmed day and time: "Fri 11 Dec · Night".
    var confirmedWhenText: String? {
        guard let confirmedDate else { return nil }
        guard let parts = confirmedParts, parts.isTimeSet else { return confirmedDate.lammahShortDay }
        return "\(confirmedDate.lammahShortDay) · \(parts.summary)"
    }

    // MARK: Venue vote

    /// Venue votes per place, most votes first.
    var venueVoteCounts: [(venue: Venue, voterIds: [String])] {
        venues
            .map { venue in (venue: venue, voterIds: venueVotes.filter { $0.value == venue.id }.map(\.key).sorted()) }
            .sorted { $0.voterIds.count > $1.voterIds.count }
    }

    // MARK: Attendance and costs

    /// Members who haven't said yet if they are coming.
    var waitingForAttendance: [String] { memberIds.filter { attendance?[$0] == nil } }

    /// Every member has answered "Are you coming?".
    var everyoneAnsweredAttendance: Bool { !memberIds.isEmpty && waitingForAttendance.isEmpty }

    /// The host confirmed everything.
    var isFinalised: Bool { finalisedAt != nil }

    /// Each person's share is only shown once the host has confirmed everything and everyone
    /// has answered, because the split depends on who is coming.
    var sharesVisible: Bool { isFinalised && everyoneAnsweredAttendance }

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
        guard stage == .confirmed || stage == .completed else { return false }
        if endsAt != nil { return hasEnded() }
        return stage == .completed
    }

    /// Members who said they are coming. Before they answer, nobody is counted.
    var attendingIds: [String] { memberIds.filter { attendance?[$0] == true } }

    var childrenComing: Int { attendingIds.reduce(0) { $0 + (childrenCount[$1] ?? 0) } }

    var hasCosts: Bool { confirmedVenue?.cost != nil || !optionalCosts.isEmpty }

    /// Venue price plus the shared extras (each extra's `amount` is a total for the group).
    var sharedTotal: Money {
        let venue = confirmedVenue?.cost?.price ?? .zero
        return optionalCosts.filter(\.isShared).reduce(venue) { $0 + $1.amount }
    }

    /// What each person attending owes. Shared costs are split by weight (equal: one share
    /// each; weighted: adult 1, child under 12 half). An extra that is not shared costs its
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
