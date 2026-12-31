// AdminModels.swift
// Tasks X3 (Sarah Aljannusani): what the administrator screens work with.
//
//   adminLog/{id}  → AdminAction: one line per admin action (who, what, to whom, why).
//                    Written by the app at the moment of the action; nobody can edit or
//                    delete it afterwards (see firebase/firestore.rules). Read in Manage.
//
// AdminGroup is not saved anywhere: it's one row of the Groups list, made from a Jam'iya,
// a Lammah or a Qattah, so the admin screens can show all three the same way.

import Foundation

struct AdminAction: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case restrict, unrestrict, removeMember, closeGroup, deleteGroup
        /// Reports (X2) and Manage (X5)
        case resolveReport, warn, pauseFeature, resumeFeature, announce, endAnnouncement
        /// Switched Important on or off on an announcement that is showing.
        case markImportant, unmarkImportant
        /// The super admin turned another admin's access off or back on.
        case deactivateAdmin, reactivateAdmin
        /// Answered a Jam'iya payment its receiver didn't (from a report).
        case decidePayment
        /// A member's question was answered (only by the admin who took it).
        case answerQuestion
        /// A payment report: the host was asked to check the payment.
        case remindHost
        /// A running group with a problem: nobody new can join while an admin looks at it.
        case startReview, endReview
        /// An admin decided a member's appeal against their restriction.
        case decideAppeal
    }
    enum Target: String, Codable, Sendable { case user, jamiya, lammah, qattah, report, app }

    var id: String
    var kind: Kind
    var adminId: String
    var adminName: String
    var target: Target
    var targetId: String
    var targetName: String
    /// The member it was about, for group actions (e.g. who was removed).
    var personId: String? = nil
    var personName: String? = nil
    var note: String? = nil
    var createdAt: Date = .now
}

extension AdminAction.Target {
    init(_ module: Module) {
        switch module {
        case .jamiya: self = .jamiya
        case .lammah: self = .lammah
        case .qattah: self = .qattah
        }
    }
}

/// How long "Restrict account" lasts.
enum RestrictionLength: String, CaseIterable, Identifiable, Sendable {
    case week, month, untilLifted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: "7 days"
        case .month: "30 days"
        case .untilLifted: "Until lifted"
        }
    }

    /// When it ends by itself, or nil for "until an admin lifts it".
    func end(from start: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .week: calendar.date(byAdding: .day, value: 7, to: start)
        case .month: calendar.date(byAdding: .day, value: 30, to: start)
        case .untilLifted: nil
        }
    }
}

/// Where a group is in its life, the same three steps for every feature.
enum GroupPhase: String, CaseIterable, Identifiable, Sendable {
    case waiting, active, finished
    var id: String { rawValue }

    /// The chip / badge text, in each feature's own words.
    func title(for module: Module) -> String {
        switch (module, self) {
        case (.jamiya, .waiting): "Waiting"
        case (.jamiya, .active): "Running"
        case (.lammah, .waiting): "Planning"
        case (.lammah, .active): "Confirmed"
        case (.qattah, .waiting): "Waiting"
        case (.qattah, .active): "Collecting"
        case (.qattah, .finished): "Closed"
        case (_, .finished): "Finished"
        }
    }

    /// Which phases a feature actually has (a Qattah collects from the start).
    static func phases(for module: Module) -> [GroupPhase] {
        module == .qattah ? [.active, .finished] : [.active, .waiting, .finished]
    }
}

/// One group in the admin Groups list, whatever feature it belongs to.
struct AdminGroup: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case jamiya(Jamiya), lammah(Lammah), qattah(Qattah)
    }

    let source: Source

    var id: String {
        switch source {
        case .jamiya(let j): j.id
        case .lammah(let l): l.id
        case .qattah(let q): q.id
        }
    }

    var module: Module {
        switch source {
        case .jamiya: .jamiya
        case .lammah: .lammah
        case .qattah: .qattah
        }
    }

    var name: String {
        switch source {
        case .jamiya(let j): j.name
        case .lammah(let l): l.title
        case .qattah(let q): q.title
        }
    }

    var hostId: String {
        switch source {
        case .jamiya(let j): j.hostId
        case .lammah(let l): l.hostId
        case .qattah(let q): q.hostId
        }
    }

    /// Everyone in it, host included (invited people too, they're on the list).
    var memberIds: [String] {
        switch source {
        case .jamiya(let j): j.memberIds
        case .lammah(let l): l.participantIds
        case .qattah(let q): q.participantIds
        }
    }

    var createdAt: Date {
        switch source {
        case .jamiya(let j): j.createdAt
        case .lammah(let l): l.createdAt
        case .qattah(let q): q.createdAt
        }
    }

    var phase: GroupPhase {
        switch source {
        case .jamiya(let j):
            switch j.status {
            case .waiting: .waiting
            case .active: .active
            case .completed: .finished
            }
        case .lammah(let l):
            switch l.stage {
            case .collectingAvailability, .dateVote, .venueVote: .waiting
            case .confirmed: .active
            case .completed: .finished
            }
        case .qattah(let q):
            q.status == .closed ? .finished : .active
        }
    }

    var isFinished: Bool { phase == .finished }

    /// The second line of a row: money and progress, in a few words.
    var summary: String {
        switch source {
        case .jamiya(let j):
            switch j.status {
            case .waiting:
                let missing = max(j.memberCount - j.memberIds.count, 0)
                return missing == 0
                    ? "\(j.monthlyContribution.formatted()) a month · full"
                    : "\(j.monthlyContribution.formatted()) a month · waiting for \(missing) more"
            case .active:
                return "\(j.monthlyContribution.formatted()) a month · Round \(j.currentRound) of \(j.memberCount)"
            case .completed:
                return "\(j.monthlyContribution.formatted()) a month · finished"
            }
        case .lammah(let l):
            if let date = l.confirmedDate {
                return "On \(date.formatted(.dateTime.day().month(.abbreviated)))"
            }
            return "Still planning"
        case .qattah(let q):
            if let target = q.target, q.kind == .target {
                return "\(q.collected.formatted()) of \(target.formatted()) collected"
            }
            return "\(q.collected.formatted()) of \(q.total.formatted()) paid"
        }
    }

    /// A confirmed Lammah whose day hasn't come yet: closing it cancels a real plan.
    var upcomingLammahDate: Date? {
        guard case .lammah(let l) = source, !isFinished, let date = l.confirmedDate,
              date >= Calendar.current.startOfDay(for: .now) else { return nil }
        return date
    }

    // MARK: What an admin may do (task X3)
    //
    // One rule for all three features: an admin never changes who owes what. While money is
    // still owed or a Jam'iya is turning, Remove / Close / Delete are greyed out with the reason
    // (an admin will be able to Freeze a group in Manage instead).

    /// Still owes the host money in this Qattah (has a share and hasn't paid all of it).
    func owes(_ userId: String) -> Bool {
        guard case .qattah(let q) = source, userId != q.hostId, let share = q.shares[userId] else { return false }
        return (q.paid[userId] ?? .zero) < share
    }

    /// The members an admin may remove: never the host; in a Qattah only someone who neither
    /// paid nor owes anything; in a Jam'iya only before it starts.
    var removableIds: [String] {
        guard removeBlockedReason == nil else { return [] }
        return memberIds.filter { id in
            guard id != hostId else { return false }
            if case .qattah(let q) = source {
                return (q.paid[id] ?? .zero) == .zero && !owes(id)
            }
            return true
        }
    }

    /// Why nobody can be removed right now (nil: someone can).
    var removeBlockedReason: String? {
        if isFinished { return "Already finished." }
        if case .lammah(let l) = source, l.isOver { return "This Lammah has already happened." }
        if case .jamiya(let j) = source, j.status != .waiting {
            return "Not after a Jam'iya has started: everyone's turn depends on the full circle."
        }
        if case .qattah = source, memberIds.allSatisfy({ $0 == hostId || owes($0) || hasPaidSomething($0) }) {
            return "Everyone in it owes or has paid money, so removing them would change who pays what."
        }
        if memberIds.allSatisfy({ $0 == hostId }) { return "Only the host is in it." }
        return nil
    }

    /// Why it can't be closed right now (nil: it can).
    var closeBlockedReason: String? {
        if isFinished { return "Already finished." }
        switch source {
        case .jamiya(let j) where j.status != .waiting:
            return "Not while a Jam'iya is running: some took the pot and others haven't yet."
        case .qattah where memberIds.contains(where: owes):
            return "Some people still owe money. It closes by itself when everyone has paid."
        default:
            return nil
        }
    }

    /// Why it can't be deleted (nil: it can). Delete is only for fake or test
    /// groups, and only the super admin has it (31 Dec).
    var deleteBlockedReason: String? {
        switch source {
        // One that was closed before it started never had any money in it.
        case .jamiya(let j) where j.status != .waiting && !j.closedBeforeStarting:
            return "Not after money has moved: everyone keeps the history."
        case .qattah(let q) where q.paid.contains(where: { $0.key != q.hostId && $0.value > .zero }):
            return "Not after money has moved: everyone keeps the history."
        default:
            return nil
        }
    }

    /// Someone new can still get in (a code, an invitation, or the host adding them), so
    /// "Under review" has something to stop:
    ///   Jam'iya · until it starts      Lammah · until it's completed
    ///   Qattah  · while its code works, an invitation waits, or the host can still add people
    var takesNewPeople: Bool {
        switch source {
        case .jamiya(let j): j.status == .waiting
        case .lammah(let l): l.stage != .completed
        case .qattah(let q):
            q.openJoinCode != nil || q.canEditPeople || q.currentIds.contains(where: q.isInvited)
        }
    }

    /// What putting it under review does, in one line.
    var reviewEffect: String {
        // No payments in a Lammah, or in a Jam'iya that hasn't started: then they aren't mentioned.
        takesNewPeople ? "Nobody new can join\(hostCanDelete ? ", and the host can't delete it," : "") while you look at it. Members see a banner\(hasMoney ? "; payments carry on" : "")."
            : "Members see a banner while you look at it.\(hasMoney ? " Payments and turns carry on." : "")"
    }

    /// The app gives the host a Delete: a Jam'iya until it starts, a Lammah always, never a Qattah.
    private var hostCanDelete: Bool {
        switch source {
        case .jamiya(let j): j.status == .waiting
        case .lammah: true
        case .qattah: false
        }
    }

    /// One plain sentence above the actions, only when something can't be done:
    /// where the group is and why. nil: everything is allowed, so there's nothing to explain.
    /// Everything follows two questions: is it finished? has money moved or is money owed?
    /// Only the super admin deletes groups, so nobody else reads why one can't be deleted.
    func manageSummary(superAdmin: Bool) -> String? {
        if isFinished {
            return "Finished: it's kept as history, so nothing can be changed."
                + (superAdmin && deleteBlockedReason == nil ? " You can still delete it." : "")
        }
        switch source {
        case .jamiya(let j) where j.status != .waiting:
            return "Running: money is moving between members every month, so nothing can be changed until the last round."
        case .jamiya, .lammah:
            return nil
        case .qattah(let q):
            if q.kind == .target || q.kind == .flexible {
                guard superAdmin, deleteBlockedReason != nil else { return nil }
                return "A collection: people give what they like, so nobody owes a set amount. It can be closed;"
                    + " it can't be deleted because people have paid into it."
            }
            if memberIds.contains(where: owes) {
                return "Some people still owe money: nobody who owes or paid can be removed, and it can't be closed yet."
            }
            if superAdmin, deleteBlockedReason != nil {
                return "Nobody owes money anymore, so it can be closed. It can't be deleted: people have paid into it."
            }
            return nil
        }
    }

    var canRemoveMembers: Bool { !removableIds.isEmpty }
    /// Payments come up: a Jam'iya that started, or a Qattah (it collects from the start).
    var hasMoney: Bool {
        switch source {
        case .jamiya(let j): j.status != .waiting
        case .qattah: true
        case .lammah: false
        }
    }
    var canClose: Bool { closeBlockedReason == nil }
    var canDelete: Bool { deleteBlockedReason == nil }

    private func hasPaidSomething(_ userId: String) -> Bool {
        guard case .qattah(let q) = source else { return false }
        return (q.paid[userId] ?? .zero) > .zero
    }
}

extension AdminAction {
    /// "Restricted", "Removed a member"… for the action log.
    var title: String {
        switch kind {
        case .restrict: "Restricted an account"
        case .unrestrict: "Lifted a restriction"
        case .removeMember: "Removed a member"
        case .closeGroup: "Closed a group"
        case .deleteGroup: "Deleted a group"
        case .resolveReport: "Resolved a report"
        case .decideAppeal: "Looked at an appeal"
        case .warn: "Sent a warning"
        case .pauseFeature: "Paused a feature"
        case .resumeFeature: "Turned a feature back on"
        case .announce: "Posted an announcement"
        case .endAnnouncement: "Ended an announcement"
        case .markImportant: "Marked an announcement Important"
        case .unmarkImportant: "Turned Important off"
        case .deactivateAdmin: "Deactivated an admin"
        case .reactivateAdmin: "Reactivated an admin"
        case .decidePayment: "Decided on a payment"
        case .answerQuestion: "Answered a question"
        case .remindHost: "Asked a host to check a payment"
        case .startReview: "Put a group under review"
        case .endReview: "Ended a group's review"
        }
    }
}

extension Report.Outcome {
    var title: String {
        switch self {
        case .noAction: "No action needed"
        case .warning: "Send a warning"
        case .restrict: "Restrict the account"
        }
    }

    var detail: String { detail(hasMoney: false) }

    /// `hasMoney`: the group is a running Jam'iya or a Qattah, so payments come up.
    func detail(hasMoney: Bool) -> String {
        switch self {
        case .noAction: "Nothing was wrong, or it's already sorted. The reporter sees it in Report a problem."
        case .warning: "The member gets a warning notification. Nothing else changes."
        case .restrict: hasMoney
            ? "The member can't create, join or accept new groups for a while. Their current groups keep running and they still pay what they owe."
            : "The member can't create, join or accept new groups for a while. Their current groups keep working."
        }
    }

    /// Warning and Restrict need to know who the report is about.
    var needsPerson: Bool { self != .noAction }
}

/// Manage → Feature status (task X5): an administrator can pause creating and joining in one
/// feature while it has a problem. Groups that already exist keep working.
/// Saved in appConfig/features; everyone signed in can read it, only admins can change it.
struct FeatureStatus: Codable, Hashable, Sendable {
    var id: String = "features"
    var jamiyaPaused: Bool = false
    var lammahPaused: Bool = false
    var qattahPaused: Bool = false
    /// Shown to members on the paused tab, e.g. "We're fixing a payment problem."
    var message: String? = nil

    func isPaused(_ module: Module) -> Bool {
        switch module {
        case .jamiya: jamiyaPaused
        case .lammah: lammahPaused
        case .qattah: qattahPaused
        }
    }

    mutating func set(_ module: Module, paused: Bool) {
        switch module {
        case .jamiya: jamiyaPaused = paused
        case .lammah: lammahPaused = paused
        case .qattah: qattahPaused = paused
        }
    }

    var anyPaused: Bool { Module.allCases.contains(where: isPaused) }

    // MARK: Emergency controls (28 Dec): what's paused, for whom, why, until when

    /// The newer, finer pause for each feature (nil: nothing paused that way). Saved as
    /// "jamiyaPause", "lammahPause", "qattahPause"; the rules read the same names.
    var jamiyaPause: ModulePause? = nil
    var lammahPause: ModulePause? = nil
    var qattahPause: ModulePause? = nil

    func pause(_ module: Module) -> ModulePause? {
        switch module {
        case .jamiya: jamiyaPause
        case .lammah: lammahPause
        case .qattah: qattahPause
        }
    }

    mutating func setPause(_ module: Module, _ pause: ModulePause?) {
        switch module {
        case .jamiya: jamiyaPause = pause
        case .lammah: lammahPause = pause
        case .qattah: qattahPause = pause
        }
        set(module, paused: false)   // the old all-or-nothing switch isn't used any more
    }

    /// Is this action stopped for this member right now? `accountCreatedAt`: when their
    /// account was made (a security pause only stops accounts newer than 7 days).
    func blocks(_ module: Module, _ action: PauseAction, accountCreatedAt: Date?, now: Date = .now) -> Bool {
        if isPaused(module) { return true }   // an old full pause, made before 28 Dec
        guard let pause = pause(module), pause.isActive(at: now), pause.covers(action) else { return false }
        return pause.appliesTo(accountCreatedAt: accountCreatedAt, now: now)
    }
}

/// What a pause stops.
enum PauseAction: String, Codable, Sendable { case create, join }

/// Why a feature is paused. It decides who is stopped (see ModulePause.scope).
enum PauseReason: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Scams, spam or fake groups: these come from new accounts, so only they're stopped.
    case security
    /// A bug: it affects everyone, so everyone is stopped.
    case technical
    var id: String { rawValue }
    var title: String {
        switch self {
        case .security: "Security (scams, spam, fake groups)"
        case .technical: "Technical problem (a bug)"
        }
    }
    var whoIsStopped: String {
        switch self {
        case .security: "Only accounts newer than 7 days"
        case .technical: "Everyone"
        }
    }
    /// What members read when no note was written.
    var defaultNote: String {
        switch self {
        case .security: "We're checking some suspicious activity."
        case .technical: "We're fixing a problem."
        }
    }
}

/// How long a pause lasts. Normal admins: 1 hour at most; longer needs the super admin.
enum PauseLength: String, CaseIterable, Identifiable, Sendable {
    case hour, day, untilEnded
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hour: "1 hour"
        case .day: "1 day"
        case .untilEnded: "Until I end it"
        }
    }
    func end(from now: Date) -> Date? {
        switch self {
        case .hour: now.addingTimeInterval(3600)
        case .day: now.addingTimeInterval(24 * 3600)
        case .untilEnded: nil
        }
    }
    /// What this admin may choose.
    static func choices(superAdmin: Bool) -> [PauseLength] { superAdmin ? allCases : [.hour] }
}

/// One feature's pause. It ends by itself at `until` (the app and the rules both compare
/// it with the time now), so a forgotten pause can't stay on.
struct ModulePause: Codable, Hashable, Sendable {
    var create = false
    var join = false
    var until: Date?
    var reason: PauseReason = .technical
    /// "newAccounts" for a security pause, "everyone" for a technical one (the rules read it).
    var scope = "everyone"
    var note: String?
    var byName: String?
    /// Who paused it, so the super admin sees another admin's pause in the bell (30 Dec).
    var byId: String?
    /// A normal admin (1 hour at most) asked the super admin to make it longer.
    var wantsLonger = false
    /// A normal admin can only stop new accounts; they asked the super admin to stop everyone.
    var wantsEveryone = false
    /// Anything asked of the super admin and not done yet.
    var asksSuperAdmin: Bool { wantsLonger || wantsEveryone }
    /// "for longer", "for everyone", "for longer and for everyone".
    var askText: String {
        switch (wantsLonger, wantsEveryone) {
        case (true, true): "for longer and for everyone"
        case (true, false): "for longer"
        default: "for everyone"
        }
    }
    var startedAt: Date?
    /// When it was ended (or ran out): Needs you watches for new reports for 24 hours after.
    var endedAt: Date?

    static let newAccountDays: Double = 7

    /// onlyNew: chosen by the admin (30 Dec); nil = from the reason (security → new accounts).
    init(create: Bool, join: Bool, until: Date?, reason: PauseReason, note: String?, byName: String?,
         startedAt: Date?, onlyNew: Bool? = nil) {
        self.create = create
        self.join = join
        self.until = until
        self.reason = reason
        self.scope = (onlyNew ?? (reason == .security)) ? "newAccounts" : "everyone"
        self.note = note
        self.byName = byName
        self.startedAt = startedAt
    }

    /// Missing fields (an older document) count as "not set".
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        create = try c.decodeIfPresent(Bool.self, forKey: .create) ?? false
        join = try c.decodeIfPresent(Bool.self, forKey: .join) ?? false
        until = try c.decodeIfPresent(Date.self, forKey: .until)
        reason = (try? c.decodeIfPresent(PauseReason.self, forKey: .reason)) ?? .technical
        scope = try c.decodeIfPresent(String.self, forKey: .scope) ?? "everyone"
        note = try c.decodeIfPresent(String.self, forKey: .note)
        byName = try c.decodeIfPresent(String.self, forKey: .byName)
        byId = try c.decodeIfPresent(String.self, forKey: .byId)
        wantsLonger = try c.decodeIfPresent(Bool.self, forKey: .wantsLonger) ?? false
        wantsEveryone = try c.decodeIfPresent(Bool.self, forKey: .wantsEveryone) ?? false
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt)
        endedAt = try c.decodeIfPresent(Date.self, forKey: .endedAt)
    }

    var onlyNewAccounts: Bool { scope == "newAccounts" }

    func isActive(at now: Date = .now) -> Bool {
        (create || join) && (until.map { now < $0 } ?? true)
    }

    func covers(_ action: PauseAction) -> Bool { action == .create ? create : join }

    func appliesTo(accountCreatedAt: Date?, now: Date = .now) -> Bool {
        guard onlyNewAccounts else { return true }
        guard let made = accountCreatedAt else { return false }
        return now.timeIntervalSince(made) < Self.newAccountDays * 24 * 3600
    }

    /// When it stopped: ended by an admin, or its time ran out.
    func finishedAt(now: Date = .now) -> Date? {
        if let endedAt { return endedAt }
        if let until, until <= now, create || join { return until }
        return nil
    }

    /// "new groups and joining", "new groups", "joining".
    func whatText(_ module: Module) -> String {
        switch (create, join) {
        case (true, true): "new \(module.pluralName) and joining"
        case (true, false): "new \(module.pluralName)"
        default: "joining \(module.pluralName)"
        }
    }
}

/// Manage → Announcements (task X5): one short message at the top of every member's Home.
struct Announcement: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var body: String
    var adminId: String
    var adminName: String
    var isActive: Bool = true
    var createdAt: Date = .now
    /// It stops showing by itself at this time (nil: until an admin ends it).
    var endsAt: Date? = nil
    /// Important: members can't close it (no X). It stays until an admin ends it or
    /// switches Important off. Optional, because older announcements don't have it saved.
    var important: Bool? = nil

    var isImportant: Bool { important == true }

    /// On members' Home right now: not ended, and its end time hasn't passed.
    func isShowing(at now: Date = .now) -> Bool {
        isActive && (endsAt.map { $0 > now } ?? true)
    }

    /// Switches Important on or off. An important one has no end time: it stays until an
    /// admin acts.
    mutating func setImportant(_ isOn: Bool) {
        important = isOn
        if isOn { endsAt = nil }
    }

    /// What a member's Home shows, top to bottom: every important one, then the newest
    /// ordinary one unless this member closed it. So a new ordinary announcement never
    /// pushes an important one away.
    static func forHome(_ all: [Announcement], hidden: Set<String>, at now: Date = .now) -> [Announcement] {
        let showing = all.filter { $0.isShowing(at: now) }.sorted { $0.createdAt > $1.createdAt }
        let newest = showing.first { !$0.isImportant }
        return showing.filter(\.isImportant) + [newest].compactMap { $0 }.filter { !hidden.contains($0.id) }
    }
}

/// How long a new announcement shows.
enum AnnouncementLength: String, CaseIterable, Identifiable, Sendable {
    case untilEnded, day, threeDays, week
    var id: String { rawValue }
    var title: String {
        switch self {
        case .untilEnded: "Until I end it"
        case .day: "1 day"
        case .threeDays: "3 days"
        case .week: "1 week"
        }
    }
    func end(from date: Date) -> Date? {
        switch self {
        case .untilEnded: nil
        case .day: date.addingTimeInterval(24 * 3600)
        case .threeDays: date.addingTimeInterval(3 * 24 * 3600)
        case .week: date.addingTimeInterval(7 * 24 * 3600)
        }
    }
}

// MARK: - Private restriction details

/// restrictions/{userId}: why an account is restricted. Kept apart from users/{userId}
/// because any signed-in member can open a profile (to show names in groups), and the
/// reason is private. Only the member it's about and administrators can read it.
struct AccountRestriction: Codable, Identifiable, Hashable, Sendable {
    /// The restricted member's user id (same as the document id).
    var id: String
    /// The administrator's short reason, if they gave one.
    var note: String?
    /// The administrator who restricted the account.
    var adminId: String
    var createdAt: Date = .now
}

// MARK: - Group under review

/// groupReviews/{groupId}: an administrator is looking at this group. Nobody new can be added,
/// join or accept an invitation (the app checks it, see ensureOpen; for a Qattah the rules too), and its members see a banner.
/// Only offered while new people can still get in (AdminGroup.takesNewPeople).
/// Existing members, payments and history carry on as usual. Deleted when the review ends.
struct GroupReview: Codable, Identifiable, Hashable, Sendable {
    /// The group's id (same as the document id).
    var id: String
    var module: Module
    var groupName: String
    var adminId: String
    var createdAt: Date = .now

    static let blockedMessage = "This group is under review by the Benah team, so nobody new can be added or join right now."

    /// Throws if the group is under review (used before adding people, joining
    /// or accepting an invitation).
    static func ensureOpen(_ groupId: String, store: DataStore) async throws {
        if (try? await store.get(GroupReview.self, at: FirestorePath.groupReview(groupId))) != nil {
            throw GroupReviewError.underReview
        }
    }
}

enum GroupReviewError: LocalizedError, Equatable {
    case underReview
    var errorDescription: String? { GroupReview.blockedMessage }
}

// MARK: - Staff record

/// admins/{uid}: this account is staff. Made by hand in the Firebase console.
///   name        "Benah Admin · Sarah" (a label for the console; the app shows the full name)
///   superAdmin  true for ONE account: sees every admin's actions, can turn admins off and delete a group
///   active      false = turned off by the super admin (missing counts as on)
struct StaffRecord: Codable, Hashable, Sendable {
    /// The admin's user id (the document id).
    var id: String?
    var name: String?
    var superAdmin: Bool?
    var active: Bool?

    var isSuperAdmin: Bool { superAdmin == true }
    var isActive: Bool { active != false }
}

/// Ready-made reasons an admin can pick, then edit (29 Dec, Sarah). One list for warnings and
/// restrictions (a report or a person's page) and one for removing a member from a group.
enum AdminNoteTemplates {
    // 30 Dec (Sarah): only what an admin can check in Benah (payments, shares, the group's
    // details). Nothing about behaviour: there's no chat, swap requests are one at a time,
    // reminders once an hour, and nobody can be pushed out of a running Jam'iya.

    /// Warning or restriction from a person's page (any feature).
    static let behaviour = [
        "Not paying on time",
        "Not paying their share",
        "Stopped paying after receiving the payout",
        "Recording payments that weren't made",
        "Fake screenshot or reference",
        "Fake or misleading information",
        "Collecting money outside Benah",
    ]
    static let removeMember = [
        "Joined with a fake name",
        "Not part of this group",
        "Asked to be removed",
    ]

    /// What a member can pick on "Tell us more", made for each feature and reason. The admin
    /// sees the same list, so the warning matches what the member chose.
    /// The host's own situations first (30 Dec, Sarah): members who disagree, don't answer, or
    /// say they paid the host. Only things an admin can check in the payments and reminders.
    static func forMember(reason: String, module: Module?, byHost: Bool) -> [String] {
        let mine = forMember(reason: reason, module: module)
        guard byHost else { return mine }
        return (forHost[reason] ?? []) + mine
    }

    static let forHost: [String: [String]] = [
        ReportReason.paidNotConfirmed: [disagree],
        ReportReason.notPaying: ["Doesn't record or answer their payments, even after reminders"],
        ReportReason.fakeProof: ["Says they paid me, but it didn't arrive",
                                 "The screenshot or reference doesn't match what I received"],
        ReportReason.other: [disagree],
    ]
    static let disagree = "Two members disagree about a payment: one says they paid, the other says it didn't arrive"

    static func forMember(reason: String, module: Module?) -> [String] {
        switch (reason, module) {
        case (ReportReason.notPaying, .qattah):
            ["Not paying their share", "Not paying on time"]
        case (ReportReason.notPaying, _):
            ["Not paying on time", "Not paying their share", "Stopped paying after receiving the payout"]
        case (ReportReason.saidNotReceived, _):
            ["Saying a payment didn't arrive when it did"]
        case (ReportReason.stranger, _):
            ["Joined with a fake name", "Not part of this group"]
        case (ReportReason.fakeProof, _):
            ["Recording payments that weren't made", "Fake screenshot or reference"]
        case (ReportReason.wrongAmount, .qattah):
            ["My share is more than it should be", "The split isn't fair", "I was charged for something I didn't order"]
        case (ReportReason.wrongAmount, _):
            ["The monthly contribution is wrong", "The payout is wrong"]
        case (ReportReason.fakeGroup, .lammah):
            ["The gathering isn't real", "Collecting money outside Benah"]
        case (ReportReason.fakeGroup, _):
            ["The group isn't real", "Collecting money outside Benah"]
        case (ReportReason.wrongInfo, .lammah):
            ["The place is wrong or doesn't exist", "Wrong date or time"]
        case (ReportReason.wrongInfo, .qattah):
            ["The total or the items are wrong", "Fake or misleading information"]
        case (ReportReason.wrongInfo, _):
            ["The start date or payment day is wrong", "Fake or misleading information"]
        default:
            []   // "Something else": the member writes it
        }
    }

    /// Every ready reason, to know when a note is one of them.
    private static var all: [String] {
        let reasons = ReportReason.payment + [ReportReason.saidNotReceived, ReportReason.stranger, ReportReason.fakeGroup, ReportReason.wrongInfo]
        let modules: [Module?] = [.jamiya, .lammah, .qattah]
        return behaviour + removeMember + PaymentDecision.notes + forHost.values.flatMap { $0 }
            + reasons.flatMap { r in modules.flatMap { forMember(reason: r, module: $0) } }
    }

    /// After a colon in a sentence a ready reason starts with a small letter:
    /// "…in favourites: not paying on time…". What an admin typed stays as typed.
    static func afterColon(_ note: String) -> String {
        guard let first = note.first, all.contains(where: { note.hasPrefix($0) })
        else { return note }
        return first.lowercased() + note.dropFirst()
    }
}

/// A report about someone is open (29 Dec, Sarah): saved by the reporter next to the report,
/// with only the reported person's id, never who reported. That person can read it (so Delete
/// account can wait), admins remove it when the report is closed. Id = the report's id.
struct ReportHold: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var userId: String
    var createdAt: Date = .now
}

/// A group with an open report (30 Dec, Sarah): its host can't delete it until Benah's team
/// is done, so a fake group can't be deleted to hide it. Id = the group's id. It names one of
/// the open reports (never who sent it); admins remove it when the last one is closed.
/// "Put under review" saves one too, without a report, kept until the review ends (31 Dec).
struct GroupHold: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var reportId: String
    var createdAt: Date = .now

    /// In `reportId` when it's held by a review and nobody reported it.
    static let review = "review"

    static let message = "This group can't be deleted right now. Benah's team is looking at something in it. You can delete it once that's done."

    /// Before a host deletes a group. If it can't be read, the delete goes on and the rules decide.
    static func ensureCanDelete(_ groupId: String, store: DataStore) async throws {
        if (try? await store.get(GroupHold.self, at: FirestorePath.groupHold(groupId))) != nil {
            throw GroupHoldError.held
        }
        // A review that started before reviews saved a hold.
        if (try? await store.get(GroupReview.self, at: FirestorePath.groupReview(groupId))) != nil {
            throw GroupHoldError.held
        }
    }
}

enum GroupHoldError: LocalizedError {
    case held
    var errorDescription: String? { GroupHold.message }
}

/// Someone deleted their account (29 Dec, Sarah): only the name and when, for admins, so a
/// report about them makes sense. Shown for 30 days, then removed. Id = their user id.
struct DeletedAccount: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var deletedAt: Date = .now

    static let shownDays = 30
    func isRecent(now: Date = .now) -> Bool {
        deletedAt > now.addingTimeInterval(-Double(Self.shownDays) * 24 * 3600)
    }
}
