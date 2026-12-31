// LammahModels.swift
// Lammah = planning a gathering. The organiser either picks dates first
// ("People first": members mark availability, then vote) or a place first
// ("Place first": the place's free days and times, then members vote on one).
//
// Firestore path:
//   lammahs/{lammahId} → Lammah

import Foundation

struct Lammah: Codable, Identifiable, Hashable, Sendable {
    /// Raw values stay "dateFirst" / "placeFirst" in Firestore. On screen they are
    /// "People first" and "Place first" (Figma Create-BasicsPlanningApproach).
    enum PlanningApproach: String, Codable, Sendable { case dateFirst, placeFirst }

    enum Stage: String, Codable, Sendable {
        /// Members are marking which of the candidate days they are free.
        case collectingAvailability
        /// Voting on the best date options.
        case dateVote
        /// Voting on a venue.
        case venueVote
        /// Date and place fixed.
        case confirmed
        case completed
    }

    var id: String
    var title: String
    var description: String = ""
    var hostId: String
    /// Everyone who can open this Lammah: the host, members and people still invited.
    /// (The security rules and the list query use this field.)
    var participantIds: [String]
    /// People invited who haven't accepted or declined yet (also in participantIds).
    var invitedIds: [String] = []
    var approach: PlanningApproach
    var stage: Stage = .collectingAvailability
    var joinCode: String
    /// The days the organiser offered (members can only mark these).
    /// Place first: the days the place is free.
    var candidateDates: [Date] = []
    /// The times that work on each candidate day: when the place is free (place first),
    /// or the parts of the day the organiser offered (people first, all day unless changed).
    var placeTimes: [DayTimes] = []
    /// userId → the days (and parts of the day) that member is free.
    var availability: [String: [DayTimes]] = [:]
    /// userId → chosen date option (for the date vote).
    var dateVotes: [String: Date] = [:]
    var venues: [Venue] = []
    /// userId → venue id (for the venue vote). "No preference" is kept in venueSkippedIds.
    var venueVotes: [String: String] = [:]
    var confirmedDate: Date?
    var confirmedVenueId: String?
    /// userId → number of children coming (AttendanceChildren screen).
    var childrenCount: [String: Int] = [:]
    var optionalCosts: [CostItem] = []
    /// Qattah created to collect the costs, if any (LinkedLammahQattah).
    var linkedQattahId: String?
    var createdAt: Date = .now

    // The fields below were added with the planning screens. They are optional so Lammahs
    // saved before they existed still load. Use the non-optional helpers in LammahPlanning.swift.

    /// The host closed the date vote (or everyone voted). nil = still open.
    var dateVoteClosed: Bool?
    /// The parts of the confirmed day that were chosen, e.g. [.maghrib, .isha].
    var confirmedParts: [DayPart]?
    /// The host opened the place vote for members. nil = host is still adding places.
    var venueVoteOpen: Bool?
    /// People who told the host none of the days work for them.
    var unavailableIds: [String]?
    /// People the confirmed date doesn't suit who chose to stay in the Lammah anyway.
    var stayingIds: [String]?
    /// People the host chose to go on without. They're asked at once to stay or leave.
    var movedOnWithoutIds: [String]?
    /// A tie where some voted for other options: the host can ask those people to choose again
    /// between the tied ones. nil = not asked; a list = who still has to (empty once done).
    var revoteIds: [String]?
    var revoteDays: [Date]?
    var revoteVenueIds: [String]?
    /// Members who must look at their days again because the host added more days.
    var staleAvailabilityIds: [String]?
    /// Every day members were asked about, kept once the list of days is narrowed or changed.
    var askedDates: [Date]?
    /// People who chose not to vote on their free days (not sure yet). They block nothing.
    var skippedIds: [String]?
    /// Days the host added after people had answered, so they can be told which.
    var addedDays: [Date]?
    /// Everyone is free on this day but at different times, and the group is voting on the time.
    var timeVoteDay: Date?
    /// userId → the part of the day they voted for (DayPart raw value).
    var timeVotes: [String: String]?
    /// The host chose to decide without the people who haven't accepted yet. They can still join.
    var goingWithoutInvited: Bool?
    /// Members who hadn't answered when the host moved on. Nobody waits for them in this step;
    /// it starts empty again in the next one.
    var passedOverIds: [String]?
    /// People who chose "no preference" in the place vote. Nobody waits for them.
    var venueSkippedIds: [String]?
    /// userId → true once they have said how many children they're bringing.
    var attendance: [String: Bool]?
    /// When the Lammah's costs were set up (nil = no costs yet).
    var costsSetUpAt: Date?
    /// When the host confirmed everything (everyone had answered). From then on attendance is
    /// fixed and each person sees their share. nil = not fully confirmed yet.
    var finalisedAt: Date?
    /// The report an admin last changed this Lammah from. The security rules check that the
    /// admin took it.
    var adminReportId: String?
    /// When an admin closed it (31 Dec). It stays in everyone's history, nothing in it changes
    /// any more, and its host can't delete it.
    var closedByAdminAt: Date?

    var confirmedVenue: Venue? { venues.first { $0.id == confirmedVenueId } }
}

/// One day and the parts of it that work, e.g. Fri 11 Dec · Maghrib + Isha.
struct DayTimes: Codable, Hashable, Sendable {
    /// 00:00 Bahrain time of the day.
    var day: Date
    var parts: [DayPart]

}

/// The parts of a day people plan around in Bahrain (Figma TimeRangeForADay).
/// Morning 8 am – 12 pm · Dhuhr 12 – 3 pm · Asr 3 – 6 pm · Maghrib 6 – 8 pm · Isha 8 – 11 pm.
enum DayPart: String, Codable, CaseIterable, Comparable, Sendable {
    case morning, dhuhr, asr, maghrib, isha

    var name: String {
        switch self {
        case .morning: "Morning"
        case .dhuhr: "Dhuhr"
        case .asr: "Asr"
        case .maghrib: "Maghrib"
        case .isha: "Isha"
        }
    }

    /// Hours on a 24-hour clock, Bahrain time.
    var startHour: Int {
        switch self {
        case .morning: 8
        case .dhuhr: 12
        case .asr: 15
        case .maghrib: 18
        case .isha: 20
        }
    }

    var endHour: Int {
        switch self {
        case .morning: 12
        case .dhuhr: 15
        case .asr: 18
        case .maghrib: 20
        case .isha: 23
        }
    }

    private var order: Int { DayPart.allCases.firstIndex(of: self) ?? 0 }
    static func < (a: DayPart, b: DayPart) -> Bool { a.order < b.order }
}

extension Array where Element == DayPart {
    /// A time was actually chosen. Times are optional: a day nobody added one to is stored with
    /// every part (so it doesn't limit anyone when matching days), and no time is shown for it.
    var isTimeSet: Bool { !isEmpty && Set(self) != Set(DayPart.allCases) }
}

struct Venue: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    /// e.g. maps.app.goo.gl/… so everyone can find it.
    var mapLink: String = ""
    var area: String = ""
    var notes: String = ""
    var suggestedBy: String
    /// nil = the place is free.
    var cost: VenueCost?
}

/// What a place costs and how it's shared (Figma Venue-AddAPlace, "This place costs money").
struct VenueCost: Codable, Hashable, Sendable {
    enum Split: String, Codable, CaseIterable, Sendable {
        /// Everyone attending pays the same.
        case equal
        /// Adult 1 share, child under the age limit half a share.
        case weighted
    }

    var price: Money
    /// Part of the price, collected early to book. Usually not refunded.
    var deposit: Money?
    /// Held for damage and returned after the Lammah.
    var insurance: Money?
    var split: Split = .equal
    /// Weighted: children younger than this pay half. nil = 12 (also places saved before the
    /// host could choose it).
    var childAgeLimit: Int?

    static let defaultChildAgeLimit = 12
    static let childAgeRange = 1...17

    /// "Equal shares" or "Children under 12 pay half".
    var splitText: String {
        split == .equal ? "Equal shares" : "Children under \(childAgeLimit ?? Self.defaultChildAgeLimit) pay half"
    }
}

struct CostItem: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var amount: Money
    /// true = everyone pays a share; false = only those who opt in.
    var isShared: Bool = true
    var optedIn: [String] = []
}
