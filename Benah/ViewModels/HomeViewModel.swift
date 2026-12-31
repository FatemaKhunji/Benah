// HomeViewModel.swift
// Task H1 – Home screen (Fatima Alrafaei).
//
// The Home screen is a summary of everything the signed-in user is part of:
//   • "Your Lists":  the user's saved groups from users/{uid}/savedGroups
//   • "Activity":    one card per Jam'iya / Lammah / Qattah that is still running, most urgent first
//   • "Coming up":   the next dates from all of them (HomeComingUp.swift)
//   • the bell:          how many notifications are unread
//
// Everything comes from the signed-in user's real data. Right after sign-up there is
// none, so Home says so and offers "Start something new".
//
// 📘 Learning note: how the screen stays live
// `start()` opens five Firestore listeners at the same time with `async let`.
// Each listener is a `for try await` loop that runs again every time the data
// changes, and updates one property. Because the class is `@Observable`, the view
// redraws by itself. When the user leaves the screen, SwiftUI cancels the `.task`
// that called `start()`, which ends every loop and closes the listeners.

import Foundation
import Observation

@Observable
@MainActor
final class HomeViewModel {
    // Raw data from Firestore. nil = not loaded yet.
    private(set) var jamiyas: [Jamiya]?
    private(set) var lammahs: [Lammah]?
    private(set) var qattahs: [Qattah]?
    private(set) var savedGroups: [SavedGroup] = []
    private(set) var unreadCount = 0
    private(set) var errorMessage: String?

    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    // MARK: - Live updates

    /// Starts every listener. Call from the view's `.task { }`.
    func start() async {
        guard let uid = session.userId else { return }
        errorMessage = nil
        async let a: Void = listenJamiyas(uid)
        async let b: Void = listenLammahs(uid)
        async let c: Void = listenQattahs(uid)
        async let d: Void = listenSavedGroups(uid)
        async let e: Void = listenUnread(uid)
        _ = await (a, b, c, d, e)
    }

    private func listenJamiyas(_ uid: String) async {
        do {
            let stream = session.store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                              whereArray: "memberIds", contains: uid)
            for try await items in stream {
                jamiyas = items
                // Host names for the Invitations rows ("Huda invited you").
                let hosts = Self.split(items, me: uid).invitations.map(\.hostId)
                if !hosts.isEmpty { Task { await MemberNames.shared.load(hosts, from: session.store) } }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func listenLammahs(_ uid: String) async {
        do {
            let stream = session.store.listen(Lammah.self, in: FirestorePath.lammahs,
                                              whereArray: "participantIds", contains: uid)
            for try await items in stream {
                lammahs = items
                LammahAutoClose.check(items, me: uid, store: session.store)
                // Host names for the invitations sheet.
                let hosts = items.filter { $0.listGroup(for: uid) == .invitation }.map(\.hostId)
                if !hosts.isEmpty { Task { await MemberNames.shared.load(hosts, from: session.store) } }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func listenQattahs(_ uid: String) async {
        do {
            let stream = session.store.listen(Qattah.self, in: FirestorePath.qattahs,
                                              whereArray: "participantIds", contains: uid)
            for try await items in stream {
                qattahs = items.filter { !$0.hasLeft(uid) }
                // Host names for the invitations sheet.
                let hosts = items.filter { $0.isInvited(uid) }.map(\.hostId)
                if !hosts.isEmpty { Task { await MemberNames.shared.load(hosts, from: session.store) } }
                QattahAutoClose.check(items, me: uid, session: session)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func listenSavedGroups(_ uid: String) async {
        do {
            for try await items in session.store.listen(SavedGroup.self, in: FirestorePath.savedGroups(of: uid)) {
                savedGroups = items.sorted { $0.createdAt > $1.createdAt }
            }
        } catch {
            // "Your Groups" is an extra on Home: if it fails, the rest still works.
            savedGroups = []
        }
    }

    private func listenUnread(_ uid: String) async {
        do {
            for try await items in session.notifications.listen(for: uid) {
                unreadCount = items.filter { !$0.isRead }.count
            }
        } catch {
            session.lastError = error.localizedDescription
        }
    }

    // MARK: - What the screen shows

    /// The greeting name, the first name.
    var firstName: String { session.currentUser?.firstName ?? "there" }
    var initials: String { session.currentUser?.initials ?? "?" }

    /// Everyone in my dated Lammahs, until 3 days after each one, unless I saved them already.
    var liveGroups: [LammahLiveGroup] {
        guard let uid = session.userId else { return [] }
        return LammahLiveGroup.unsaved(LammahLiveGroup.groups(from: lammahs ?? [], userId: uid),
                                       saved: savedGroups)
    }

    /// True until all three module lists have answered once (shows the skeleton).
    var isLoading: Bool { jamiyas == nil || lammahs == nil || qattahs == nil }

    /// A new account that is not in any group yet (Figma "Home-NewAccountWelcome").
    var isNewAccount: Bool {
        !isLoading && runningJamiyas.isEmpty && runningLammahs.isEmpty && openQattahs.isEmpty
    }

    /// Pending invitations vs Jam'iyas I'm really in that are still running. Uses the same
    /// grouping as the Jam'iya tab, so an unaccepted invitation is never "in progress".
    nonisolated static func split(_ jamiyas: [Jamiya], me uid: String?) -> (invitations: [Jamiya], running: [Jamiya]) {
        let invitations = jamiyas.filter { $0.listGroup(for: uid) == .invitation && $0.status != .completed }
        let running = jamiyas.filter { [.waiting, .active].contains($0.listGroup(for: uid)) }
        return (invitations, running)
    }

    private var runningJamiyas: [Jamiya] { Self.split(jamiyas ?? [], me: session.userId).running }

    /// Invitations waiting for my answer, newest first (the envelope in the header).
    var jamiyaInvitations: [Jamiya] {
        Self.split(jamiyas ?? [], me: session.userId).invitations.sorted { $0.createdAt > $1.createdAt }
    }
    var lammahInvitations: [Lammah] {
        (lammahs ?? []).filter { $0.listGroup(for: session.userId) == .invitation && $0.stage != .completed }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Qattah collections waiting for my answer.
    var qattahInvitations: [Qattah] {
        guard let uid = session.userId else { return [] }
        return (qattahs ?? []).filter { $0.isInvited(uid) }.sorted { $0.createdAt > $1.createdAt }
    }

    var invitationCount: Int { jamiyaInvitations.count + lammahInvitations.count + qattahInvitations.count }

    /// Lammahs I'm in (not just invited to) that haven't finished.
    /// A Lammah only counts as finished once its date and time have passed.
    // CHANGED: keeps the Lammah rule (!isOver) and dev's rule (no invitations).
    private var runningLammahs: [Lammah] {
        (lammahs ?? []).filter { !$0.isOver && $0.listGroup(for: session.userId) != .invitation }
    }

    private var openQattahs: [Qattah] {
        (qattahs ?? []).filter { !$0.isFinished && ($0.status == .open || $0.status == .voting) && !$0.invitedIds.contains(session.userId ?? "") }
    }

    /// The next three dates, soonest first.
    var comingUp: [HomeComingUp] {
        guard let uid = session.userId else { return [] }
        return HomeComingUp.next(jamiyas: jamiyas ?? [], lammahs: lammahs ?? [], me: uid)
    }

    /// Every date ahead, for the "See all" page.
    var allComingUp: [HomeComingUp] {
        guard let uid = session.userId else { return [] }
        return HomeComingUp.all(jamiyas: jamiyas ?? [], lammahs: lammahs ?? [], me: uid)
    }

    /// Every running group, newest first, turned into a row.
    private var allActivities: [HomeActivity] {
        guard let uid = session.userId else { return [] }
        let rows = runningJamiyas.map { HomeActivity(jamiya: $0, me: uid) }
            + runningLammahs.map { HomeActivity(lammah: $0, me: uid) }
            + openQattahs.map { HomeActivity(qattah: $0, me: uid) }
        return rows.sorted { $0.createdAt > $1.createdAt }
    }

    /// Invitations I haven't answered, newest first: they need me too.
    private var invitationRows: [HomeActivity] {
        let jamiyaRows = jamiyaInvitations.map { jamiya in
            var row = HomeActivity(invitation: jamiya, hostName: MemberNames.shared.name(jamiya.hostId))
            row.needsAction = true
            return row
        }
        let lammahRows = lammahInvitations.map { lammah in
            var row = HomeActivity(invitation: lammah)
            row.needsAction = true
            return row
        }
        let qattahRows = qattahInvitations.map { qattah in
            var row = HomeActivity(invitation: qattah)
            row.needsAction = true
            return row
        }
        return (jamiyaRows + lammahRows + qattahRows).sorted { $0.createdAt > $1.createdAt }
    }

    /// "Needs you": Jam'iya money first, so it's on the first cards, then invitations,
    /// then groups waiting for me to do something (pay, vote, share my days).
    var needsYou: [HomeActivity] {
        let finished = Self.finishedNeedingMe(jamiyas ?? [], me: session.userId)
        return Self.moneyFirst(invitationRows + (allActivities.filter(\.needsAction) + finished).sorted { $0.createdAt > $1.createdAt })
    }

    /// Finished Jam'iyas where I still owe money, or have a repayment to check.
    nonisolated static func finishedNeedingMe(_ jamiyas: [Jamiya], me uid: String?) -> [HomeActivity] {
        guard let uid else { return [] }
        return jamiyas.filter { $0.listGroup(for: uid) == .completed }
            .map { HomeActivity(jamiya: $0, me: uid) }.filter(\.needsAction)
    }

    /// What I owe, payments waiting for my check, payments I still have to make, then the rest as it was.
    nonisolated static func moneyFirst(_ rows: [HomeActivity]) -> [HomeActivity] {
        HomeActivity.MoneyStep.allCases.flatMap { money in rows.filter { $0.money == money } } + rows.filter { $0.money == nil }
    }

    /// "In progress": everything else that's running.
    var activities: [HomeActivity] { allActivities.filter { !$0.needsAction } }

    /// Every running group, what needs me first: the Activity cards.
    var allRunning: [HomeActivity] { needsYou + activities }

    /// Finished groups, newest first (only on the "See all" screen).
    var completed: [HomeActivity] {
        guard let uid = session.userId else { return [] }
        // One with money still owed is under "Needs you" until it's settled.
        let rows = (jamiyas ?? []).filter { $0.listGroup(for: uid) == .completed }.map { HomeActivity(jamiya: $0, me: uid) }
            .filter { !$0.needsAction }
            // CHANGED: a Lammah is completed once its date and time have passed.
            + (lammahs ?? []).filter { $0.isOver && $0.listGroup(for: uid) != .invitation }
                .map { HomeActivity(lammah: $0, me: uid) }
            + (qattahs ?? []).filter { ($0.status == .closed || $0.status == .finalised) && !$0.invitedIds.contains(uid) }
                .map { HomeActivity(qattah: $0, me: uid) }
        return rows.map { row in
            var done = row
            if done.badge != "Cancelled" { done.badge = "Completed" }
            done.badgeTone = .neutral
            done.needsAction = false
            return done
        }
        .sorted { $0.createdAt > $1.createdAt }
    }
}

// MARK: - One row in "In progress"

/// A Jam'iya, Lammah or Qattah described the same way, so one row view can draw all three.
struct HomeActivity: Identifiable, Hashable {
    let id: String
    let module: Module
    let icon: BenahIcon
    let title: String
    let subtitle: String
    var badge: String
    var badgeTone: BadgeTone
    let createdAt: Date
    /// Set for an invitation: tapping it opens this Jam'iya to accept or decline.
    var jamiyaId: String? = nil
    /// Something here waits for me (shown under "Needs you").
    var needsAction = false
    /// Jam'iya money waiting for me, most urgent first (the order on Home).
    enum MoneyStep: CaseIterable { case owe, toCheck, toPay }
    var money: MoneyStep?
    /// The group's own id ("jamiya-abc" → "abc"): tapping the row opens that group.
    var groupId: String { String(id.split(separator: "-", maxSplits: 1).last ?? "") }

    /// Not answered yet: tapping it opens the Invitations sheet.
    var isInvitation: Bool { id.hasPrefix("invitation-") }

    /// A Jam'iya invitation I haven't answered yet.
    init(invitation jamiya: Jamiya, hostName: String) {
        id = "invitation-\(jamiya.id)"
        module = .jamiya
        icon = .calendar
        title = jamiya.name
        createdAt = jamiya.createdAt
        jamiyaId = jamiya.id
        subtitle = "\(hostName) invited you · \(jamiya.monthlyContribution.formatted()) a month"
        badge = "Invitation"
        badgeTone = .info
    }

    /// A Lammah invitation I haven't answered yet.
    init(invitation lammah: Lammah) {
        id = "invitation-\(lammah.id)"
        module = .lammah
        icon = .lammah
        title = lammah.title
        createdAt = lammah.createdAt
        subtitle = "New invitation"
        badge = "Invitation"
        badgeTone = .info
    }

    /// A Qattah collection invitation I haven't answered yet.
    init(invitation qattah: Qattah) {
        id = "invitation-\(qattah.id)"
        module = .qattah
        icon = .qattah
        title = qattah.title
        createdAt = qattah.createdAt
        subtitle = "New invitation"
        badge = "Invitation"
        badgeTone = .info
    }

    init(jamiya: Jamiya, me uid: String) {
        id = "jamiya-\(jamiya.id)"
        module = .jamiya
        icon = .calendar
        title = jamiya.name
        createdAt = jamiya.createdAt
        let amount = jamiya.monthlyContribution.formatted()
        // Something for me to do: the same tag as on the Jam'iya's card.
        // (Swap requests aren't loaded on Home, so only the card shows those.)
        let mine = jamiya.myAction(uid)?.tag
        switch jamiya.status {
        case .waiting:
            // No start text once the date has passed: it's still waiting for members.
            subtitle = jamiya.daysUntilStart() < 0 ? "\(amount) a month" : "\(amount) a month · \(jamiya.startsInText)"
            badge = mine?.text ?? jamiya.cardStage()
            badgeTone = .warning
        case .active, .completed:
            subtitle = "Round \(jamiya.currentRound) of \(jamiya.memberCount) · \(amount) a month"
            let toCheck = !jamiya.paymentsToAnswer(by: uid).isEmpty
            let owes = jamiya.ledger().debts(of: uid).contains(where: \.needsPayment)
            let mustPay = jamiya.needsToPay(uid)
            if let mine {
                (badge, badgeTone) = (mine.text, mine.tone == .red ? .danger : .warning)
            } else if jamiya.status == .completed {
                (badge, badgeTone) = ("Completed", .success)
            } else if mustPay {
                // The first payment day hasn't come: "Starts tomorrow", like the card.
                (badge, badgeTone) = (jamiya.cardStage(), .neutral)
            } else if jamiya.isReceiving(uid) {
                (badge, badgeTone) = ("Your turn", .jamiya)
            } else if jamiya.currentShare(of: uid)?.waitingPayment != nil {
                (badge, badgeTone) = ("Sent", .info)
            } else {
                (badge, badgeTone) = ("Paid", .success)
            }
            needsAction = toCheck || owes || mustPay
            money = owes ? .owe : toCheck ? .toCheck : mustPay ? .toPay : nil
        }
    }

    init(lammah: Lammah, me uid: String) {
        id = "lammah-\(lammah.id)"
        module = .lammah
        icon = .lammah
        title = lammah.title
        createdAt = lammah.createdAt
        let total = lammah.participantIds.count
        switch lammah.stage {
        case .collectingAvailability:
            subtitle = "Planning · \(lammah.availability.count) of \(total) shared availability"
            badge = "Planning"
            badgeTone = .lammah
            needsAction = !lammah.hasSharedAvailability(uid)
        case .dateVote:
            let voted = lammah.participantIds.filter { lammah.hasVotedOnDate($0) }.count
            let voters = lammah.participantIds.filter(lammah.votesOnDate).count
            subtitle = "Date vote · \(voted) of \(voters) voted"
            badge = "Voting"
            badgeTone = .lammah
            needsAction = lammah.votesOnDate(uid) && !lammah.skipped.contains(uid)
                && (!lammah.hasVotedOnDate(uid) || lammah.needsRevote(uid))
        case .venueVote where !lammah.isVenueVoteOpen:
            // No places to vote on yet: only the host can do something.
            let isHost = lammah.isHost(uid)
            subtitle = isHost ? "Add places to vote on" : "Waiting for places to vote on"
            badge = isHost ? "Add places" : "Planning"
            badgeTone = .lammah
            needsAction = isHost
        case .venueVote:
            let day = lammah.confirmedDate.map { "\($0.lammahShortDay) · " } ?? ""
            subtitle = "\(day)Place vote · \(lammah.participantIds.filter { lammah.hasVotedOnVenue($0) }.count) of \(total) voted"
            badge = "Voting"
            badgeTone = .lammah
            needsAction = !lammah.skipped.contains(uid) && (!lammah.hasVotedOnVenue(uid) || lammah.needsRevote(uid))
        case .confirmed, .completed:
            let date = lammah.confirmedDate?.formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).inBahrain) ?? "Date set"
            subtitle = lammah.isClosedAlone ? "Everyone else left" : lammah.isCancelled ? "Closed by Benah's team" : "\(date) · \(total) going"
            badge = lammah.isFinalised ? "Confirmed" : "Confirming"
            badgeTone = lammah.isFinalised ? .success : .lammah
            if lammah.isCancelled {
                badge = lammah.isClosedAlone ? "Closed" : "Cancelled"
            }
        }
    }

    init(qattah: Qattah, me uid: String) {
        id = "qattah-\(qattah.id)"
        module = .qattah
        icon = .qattah
        title = qattah.title
        createdAt = qattah.createdAt
        // A flexible collection has no goal, so no "of BHD 0.000".
        let goal = qattah.kind == .flexible ? "collected" : "of \((qattah.target ?? qattah.total).formatted())"
        subtitle = "\(qattah.collected.formatted()) \(goal) · \(qattah.peopleText)"
        if qattah.status == .voting {
            badge = "Voting"
            badgeTone = .qattah
        } else if qattah.isPicking, qattah.shares[uid] == nil {
            // Receipt: I haven't chosen what I had yet.
            badge = "Choose items"
            badgeTone = .qattah
            needsAction = uid != qattah.hostId
        } else if let share = qattah.shares[uid], !qattah.hasPaid(uid) {
            badge = "You owe \(share.formatted())"
            badgeTone = .warning
            needsAction = true
        } else {
            badge = "Paid"
            badgeTone = .success
        }
    }
}