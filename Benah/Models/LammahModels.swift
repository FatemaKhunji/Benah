// LammahModels.swift
// Lammah = planning a gathering (Figma section "04 · Lammah").
//
// Two ways to plan (Create-BasicsPlanningApproach):
//   • People first (dateFirst): the organiser offers some days, everyone marks the
//     times they are free, the app finds the times that work, then the group votes
//     on a date and afterwards on a place.
//   • Place first (placeFirst): the organiser picks the place and the times it is
//     free, everyone ticks the slots they can make, then the group votes on a slot.
//
// Firestore path:
//   lammahs/{lammahId} → Lammah
//
// 📘 Learning note: why days are Strings like "2026-12-11"
// A `Date` is an exact moment, so "11 December" saved in Bahrain could read back as
// "10 December" on a phone in another time zone. A day key is just the calendar day,
// which is what a Lammah cares about. Helpers to convert live in LammahLogic.swift.

import Foundation

/// A calendar day written as "yyyy-MM-dd", e.g. "2026-12-11".
typealias DayKey = String

/// The parts of the day used in the design (TimeRangeForADay):
/// Morning 8 am – 12 pm · Dhuhr 12 – 3 pm · Asr 3 – 6 pm · Maghrib 6 – 8 pm · Isha 8 – 11 pm.
enum DayPart: String, Codable, CaseIterable, Identifiable, Comparable, Sendable {
    case morning, dhuhr, asr, maghrib, isha

    var id: String { rawValue }

    var name: String {
        switch self {
        case .morning: "Morning"
        case .dhuhr: "Dhuhr"
        case .asr: "Asr"
        case .maghrib: "Maghrib"
        case .isha: "Isha"
        }
    }

    /// Start and end hour on a 24-hour clock.
    var hours: (start: Int, end: Int) {
        switch self {
        case .morning: (8, 12)
        case .dhuhr: (12, 15)
        case .asr: (15, 18)
        case .maghrib: (18, 20)
        case .isha: (20, 23)
        }
    }

    private var order: Int { DayPart.allCases.firstIndex(of: self) ?? 0 }
    static func < (a: DayPart, b: DayPart) -> Bool { a.order < b.order }
}

/// One day and the parts of it that work. An empty `parts` list means "all day".
struct DaySlot: Codable, Hashable, Identifiable, Sendable {
    var day: DayKey
    var parts: [DayPart] = []

    var id: DayKey { day }
    var isAllDay: Bool { parts.isEmpty || Set(parts).count == DayPart.allCases.count }
    /// The parts as a sorted list, with "all day" expanded to every part.
    var resolvedParts: [DayPart] { isAllDay ? DayPart.allCases : Array(Set(parts)).sorted() }
}

/// A date the group could pick: a day plus a window of time, and who can come.
struct DateOption: Codable, Hashable, Identifiable, Sendable {
    var day: DayKey
    var parts: [DayPart]
    var availableIds: [String] = []
    var unavailableIds: [String] = []

    var id: String { day + "|" + parts.map(\.rawValue).joined(separator: ",") }
    var slot: DaySlot { DaySlot(day: day, parts: parts) }
}

struct Lammah: Codable, Identifiable, Hashable, Sendable {
    enum PlanningApproach: String, Codable, Sendable { case dateFirst, placeFirst }

    enum Stage: String, Codable, Sendable {
        /// Members are marking which of the offered days/times they are free.
        case collectingAvailability
        /// Everyone (or enough people) replied: the organiser looks at the matches.
        case needsDecision
        /// No time works for everyone: the group is asked whether to go ahead anyway.
        case groupDecision
        /// Voting on the date options.
        case dateVote
        /// Date fixed, the organiser is adding places (people first).
        case choosingVenue
        /// Voting on a place.
        case venueVote
        /// Date and place fixed: attendance, costs and reminders before confirming.
        case finalCheck
        case confirmed
        case completed
    }

    /// Where someone stands in this Lammah. Everyone involved is in `participantIds`
    /// (so they can read and answer it); this says whether they have joined yet.
    enum MemberStatus: String, Codable, Sendable { case invited, joined, declined }

    var id: String
    var title: String
    var details: String = ""
    var hostId: String
    /// Everyone involved, including people still invited. Used for "my Lammahs".
    var participantIds: [String]
    var memberStatus: [String: MemberStatus] = [:]
    /// Small line under a person's name, e.g. "From Ahmed family" or "Contact · just added".
    var memberSource: [String: String] = [:]
    var approach: PlanningApproach
    var stage: Stage = .collectingAvailability
    var joinCode: String

    /// The days (and, place first, the times) the organiser offered.
    var candidateDays: [DaySlot] = []
    /// userId → the days/times that member is free.
    var availability: [String: [DaySlot]] = [:]
    /// The options shown on the matching screen and in the date vote.
    var dateOptions: [DateOption] = []
    /// After "Extend the date range": the best option of the last round, kept in the new vote.
    var previousBest: DateOption?
    var voteClosesAt: Date?
    /// userId → DateOption.id
    var dateVotes: [String: String] = [:]
    var confirmedOption: DateOption?

    var venues: [Venue] = []
    /// userId → Venue.id
    var venueVotes: [String: String] = [:]
    var confirmedVenueId: String?

    /// userId → whether they come and how many children they bring.
    var attendance: [String: Attendance] = [:]
    var paymentReminders: Bool = true
    var dayBeforeReminder: Bool = true

    /// "Go ahead without Ali and Noor?" (GroupVote screen).
    var groupQuestion: GroupQuestion?

    /// Qattah created to collect the costs, if any.
    var linkedQattahId: String?
    /// Set when a Lammah is marked as finished.
    var everyonePaid: Bool = false
    var createdAt: Date = .now

    var confirmedVenue: Venue? { venues.first { $0.id == confirmedVenueId } }
}

struct Venue: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var mapLink: String = ""
    /// Shown under "Payment" on Place details, e.g. "Fatima's home, so there's nothing to pay".
    var note: String = ""
    var suggestedBy: String
    /// nil = free.
    var costs: LammahCosts?
    var addedAt: Date = .now
}

/// The money side of a place (Venue-AddAPlace and OptionalCostsSetup).
struct LammahCosts: Codable, Hashable, Sendable {
    enum Split: String, Codable, Sendable { case equal, weighted }

    /// What the cost is called on summaries, e.g. "Camp rental".
    var label: String = "Venue"
    var venuePrice: Money
    /// Part of the venue price, collected early to book.
    var deposit: Money?
    var depositDeadline: Date?
    /// Held for damage and returned after the Lammah.
    var insurance: Money?
    var split: Split = .weighted
    /// How much of a share a child counts for (an adult is 1.0).
    var childWeight: Double = 0.5

    var total: Money { venuePrice + (insurance ?? .zero) }
}

struct Attendance: Codable, Hashable, Sendable {
    var going: Bool = true
    var children: Int = 0
}

struct GroupQuestion: Codable, Hashable, Sendable {
    var option: DateOption
    /// The people who can't make it (they are informed, not asked).
    var excludedIds: [String]
    /// userId → true (agree, go ahead) / false (disagree, find new dates).
    var answers: [String: Bool] = [:]
}
