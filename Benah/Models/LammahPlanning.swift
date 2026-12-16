// LammahPlanning.swift
// Plain helpers that read a Lammah: who has answered, which day is winning, what each
// person owes. No screens and no saving here, so they are easy to test and every screen
// agrees. The saving lives in LammahService+Planning.swift.

import Foundation

/// The answer to "Go ahead without Ali and Noor?" (Figma GroupVote).
enum GoAheadAnswer: String, Codable, Sendable { case agree, disagree }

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

    var goAhead: [String: GoAheadAnswer] {
        (goAheadAnswers ?? [:]).compactMapValues(GoAheadAnswer.init(rawValue:))
    }

    // MARK: People

    /// Everyone who has accepted (the host included), in the order they were added.
    var memberIds: [String] { participantIds.filter { !invitedIds.contains($0) } }

    /// Members who can still vote or answer: not marked unavailable.
    var votingMemberIds: [String] { memberIds.filter { !unavailable.contains($0) } }

    func hasSharedAvailability(_ userId: String) -> Bool { availability[userId] != nil }

    /// Members who haven't shared their days yet.
    var waitingForAvailability: [String] {
        memberIds.filter { !hasSharedAvailability($0) && !unavailable.contains($0) }
    }

    /// Members who haven't voted on a date yet.
    var waitingForDateVote: [String] { votingMemberIds.filter { dateVotes[$0] == nil } }

    /// Members who haven't voted on a place yet.
    var waitingForVenueVote: [String] { memberIds.filter { venueVotes[$0] == nil } }

    var everyoneVotedOnDate: Bool { !votingMemberIds.isEmpty && waitingForDateVote.isEmpty }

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

    /// The date vote, most votes first (ties: earliest day first).
    var dateVoteOptions: [DateVoteOption] {
        candidateDates
            .map { day in
                DateVoteOption(day: day, voterIds: dateVotes.filter { BenahTime.startOfDay($0.value) == BenahTime.startOfDay(day) }
                    .map(\.key).sorted())
            }
            .sorted { $0.votes != $1.votes ? $0.votes > $1.votes : $0.day < $1.day }
    }

    /// The day with the most votes, or nil when nobody has voted.
    var leadingDate: Date? {
        guard let top = dateVoteOptions.first, top.votes > 0 else { return nil }
        return top.day
    }

    /// "5 hours" for the parts of a day, from the first start to the last end.
    static func hoursText(_ parts: [DayPart]) -> String? {
        guard !parts.isEmpty else { return nil }
        let hours = Set(parts).reduce(0) { $0 + ($1.endHour - $1.startHour) }
        return "\(hours) \(hours == 1 ? "hour" : "hours")"
    }

    /// The confirmed day and time: "Fri 11 Dec · Maghrib – Isha · 6:00 – 11:00 pm".
    var confirmedWhenText: String? {
        guard let confirmedDate else { return nil }
        guard let parts = confirmedParts, !parts.isEmpty else { return confirmedDate.lammahShortDay }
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
