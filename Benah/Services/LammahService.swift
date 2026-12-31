// LammahService.swift
// Every change a Lammah screen makes is saved here, so the screens stay simple
// and the rules (who can do what) live in one place. Same idea as JamiyaService.
//
// Tasks: L2 create (people first and place first)

import Foundation

enum LammahError: LocalizedError, Equatable {
    case notFound, notHost
    /// The Lammah has moved on (or hasn't reached) the step this change belongs to.
    case wrongStage, closed, closedByAdmin
    /// Something the person picked isn't allowed, with the reason to show.
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .notFound: "This Lammah couldn't be found"
        case .notHost: "Only the host can do this"
        case .wrongStage: "This Lammah has moved on, so that can't be changed any more"
        case .closed: "This Lammah has closed, so nobody new can join"
        case .closedByAdmin: "Benah's team closed this Lammah, so it stays in everyone's history and can't be deleted"
        case .invalid(let reason): reason
        }
    }
}

/// Limits for creating a Lammah, in one place so the screens and the rules agree.
enum LammahRules {
    static let nameLimit = JamiyaRules.nameLimit
    static let descriptionLimit = 120
    static let placeNameLimit = 60
    static let areaLimit = 40
    /// How many people a Lammah is for, the host included.
    static let minPeople = 3
    static let maxPeople = 50
    /// The same limits for the people the host invites (the host not counted).
    static let minInvites = minPeople - 1
    static let maxInvites = maxPeople - 1
    /// How far ahead the calendar goes.
    static let monthsAhead = 12
}

@MainActor
struct LammahService {
    let store: DataStore
    let me: AppUser

    func path(_ id: String) -> String { "\(FirestorePath.lammahs)/\(id)" }

    // MARK: - L2 · Create

    /// What the create flow collected. People first fills `candidateDates`; place first fills
    /// `venue` and `placeTimes`. Both fill `myAvailability` (empty = none of the days work).
    struct NewLammah {
        var title: String
        var description: String
        var approach: Lammah.PlanningApproach
        var invitees: [String]
        var candidateDates: [Date] = []
        /// People first: the parts of each candidate day that could work (all day unless changed).
        var candidateTimes: [DayTimes] = []
        var myAvailability: [DayTimes] = []
        /// People first: I'm not sure yet, so I'm not counted either way.
        var skipsVote = false
        var venue: Venue? = nil
        var placeTimes: [DayTimes] = []
    }

    /// Saves the new Lammah, its join code and the invitations.
    /// Both ways start by collecting everyone's free days (the host's are already in).
    /// Place first offers the days the place is free, and the place is already chosen: the host
    /// picked those days because they suit them, so they aren't asked for free days.
    func create(_ new: NewLammah) async throws -> Lammah {
        let title = new.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= LammahRules.nameLimit else {
            throw LammahError.invalid("Use 1 to 30 characters for the Lammah name")
        }
        try await PauseCheck.ensureAllowed(.lammah, .create, me: me, store: store)
        var seen: Set<String> = [me.id] // never the host, never the same person twice
        let invitees = new.invitees.filter { seen.insert($0).inserted }
        guard invitees.count >= LammahRules.minInvites else {
            throw LammahError.invalid("Invite at least \(LammahRules.minInvites) people")
        }
        guard invitees.count <= LammahRules.maxInvites else {
            throw LammahError.invalid("You can invite up to \(LammahRules.maxInvites) people")
        }
        var lammah = Lammah(id: store.newId(), title: title, description: new.description,
                            hostId: me.id, participantIds: [me.id] + invitees, invitedIds: invitees,
                            approach: new.approach, joinCode: Self.makeJoinCode())
        if new.approach == .dateFirst {
            lammah.availability = [me.id: new.myAvailability.sorted { $0.day < $1.day }]
            if new.skipsVote { lammah.skippedIds = [me.id] }
            else if new.myAvailability.isEmpty { lammah.unavailableIds = [me.id] }
        }
        switch new.approach {
        case .dateFirst:
            lammah.candidateDates = new.candidateDates.map(BenahTime.startOfDay).sorted()
            lammah.placeTimes = new.candidateTimes.sorted { $0.day < $1.day }
        case .placeFirst:
            let times = new.placeTimes.sorted { $0.day < $1.day }
            guard (2...10).contains(times.count) else { throw LammahError.invalid("Pick 2 to 10 days") }
            lammah.placeTimes = times
            lammah.candidateDates = times.map(\.day)
            // The host is free on every day and time they offer.
            lammah.availability = [me.id: times]
            if let venue = new.venue {
                lammah.venues = [venue]
                lammah.confirmedVenueId = venue.id
            }
        }

        try await store.create(lammah, at: path(lammah.id))
        let lookup = JoinCode(id: JamiyaService.normalised(lammah.joinCode), module: .lammah,
                              groupId: lammah.id, hostId: me.id)
        try await store.set(lookup, at: FirestorePath.joinCode(lookup.id))
        await notifyInvited(invitees, lammah: lammah)
        return lammah
    }

    // MARK: - Invite more

    /// Host: adds people while days are still being collected. Returns how many were new.
    @discardableResult
    func invite(_ userIds: [String], to lammahId: String) async throws -> Int {
        let myId = me.id
        guard let before = try await store.get(Lammah.self, at: path(lammahId)) else { throw LammahError.notFound }
        let new = Set(userIds).subtracting(before.participantIds).sorted()
        guard !new.isEmpty else { throw LammahError.invalid("Choose someone who isn't in this Lammah yet") }
        try await GroupReview.ensureOpen(lammahId, store: store)
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .collectingAvailability else {
                throw LammahError.invalid("The vote has started, so no one else can be invited")
            }
            let adding = new.filter { !lammah.participantIds.contains($0) }
            guard lammah.participantIds.count - 1 + adding.count <= LammahRules.maxInvites else {
                throw LammahError.invalid("A Lammah can have up to \(LammahRules.maxPeople) people")
            }
            lammah.participantIds += adding
            lammah.invitedIds += adding
        }
        await notifyInvited(new, lammah: lammah)
        return new.count
    }

    /// e.g. "L-7K2Q9": L for Lammah, then 5 letters and numbers (no O/0, I/1).
    static func makeJoinCode() -> String {
        let pool = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let suffix = String((0..<5).map { _ in pool.randomElement() ?? "X" })
        return "L-\(suffix)"
    }

    // MARK: - Delete

    /// The host deletes a Lammah they started, at any stage. Everyone else is told it was
    /// cancelled, and its join code stops working.
    func delete(_ lammahId: String) async throws {
        guard let lammah = try await store.get(Lammah.self, at: path(lammahId)) else { throw LammahError.notFound }
        guard lammah.hostId == me.id else { throw LammahError.notHost }
        guard lammah.closedByAdminAt == nil else { throw LammahError.closedByAdmin }
        try await GroupHold.ensureCanDelete(lammahId, store: store)   // open report (30 Dec, Sarah)
        // People who haven't accepted the invitation aren't told.
        let others = lammah.memberIds.filter { $0 != me.id }
        // A failed notification never stops the delete, so errors are ignored.
        if !others.isEmpty {
            try? await NotificationService(store: store)
                .send(to: others, kind: .general, module: .lammah,
                      title: "\(me.fullName) cancelled \(lammah.title)",
                      body: "This Lammah was cancelled. Contact \(me.firstName) for details.",
                      groupId: lammah.id, referenceId: DeviceNotificationContent.lammahCancelled, from: me.id)
        }
        try await store.delete(at: path(lammahId))
        try? await store.delete(at: FirestorePath.joinCode(JamiyaService.normalised(lammah.joinCode)))
    }

    // MARK: - Notifications

    /// A failed notification never undoes the Lammah itself, so errors are ignored.
    private func notifyInvited(_ userIds: [String], lammah: Lammah) async {
        guard !userIds.isEmpty else { return }
        let place = lammah.confirmedVenue.map { " at \($0.name)" } ?? ""
        let task = lammah.stage == .dateVote ? "Vote on a day" : "Pick the days you're free"
        let ask = "\(task)\(place)\(lammah.dateRangeText.map { ", \($0)" } ?? "")."
        // What the Lammah is about comes first, when the host wrote something.
        let body = lammah.description.isEmpty ? ask : "\(lammah.description)\n\(ask)"
        try? await NotificationService(store: store)
            .send(to: userIds, kind: .invitation, module: .lammah,
                  title: "\(me.fullName) invited you to \(lammah.title)", body: body,
                  groupId: lammah.id, from: me.id)
    }
}
