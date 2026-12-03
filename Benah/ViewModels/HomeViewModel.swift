// HomeViewModel.swift
// Task H1 – Home screen (Fatima Alrafaei).
//
// The Home screen is a summary of everything the signed-in user is part of:
//   • "Your activities": one tile per module with a count (2 in progress, 1 planning, 2 open)
//   • "Your people":     the first few people from users/{uid}/people
//   • "In progress":     one row per Jam'iya / Lammah / Qattah that is still running
//   • the bell:          how many notifications are unread
//   • "Invitations":     invitations not answered yet, with Accept / Decline
//
// A first-time user gets the same screen with less in it (no invitations unless
// someone invited their number, "Start new" on the tiles, no In progress).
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
    // Raw data from Firestore (or sample data). nil = not loaded yet.
    private(set) var jamiyas: [Jamiya]?
    private(set) var lammahs: [Lammah]?
    private(set) var qattahs: [Qattah]?
    private(set) var people: [Person] = []
    private(set) var unreadCount = 0
    /// Unanswered invitations, shown at the top of Home.
    private(set) var invitations: [AppNotification] = []
    /// Answered on this screen; hidden straight away, before Firestore confirms.
    private var answeredIds: Set<String> = []
    private var allNotifications: [AppNotification] = []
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
        async let d: Void = listenPeople(uid)
        async let e: Void = listenUnread(uid)
        _ = await (a, b, c, d, e)
    }

    private func listenJamiyas(_ uid: String) async {
        do {
            let stream = session.store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                              whereArray: "memberIds", contains: uid)
            for try await items in stream { jamiyas = items }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func listenLammahs(_ uid: String) async {
        do {
            let stream = session.store.listen(Lammah.self, in: FirestorePath.lammahs,
                                              whereArray: "participantIds", contains: uid)
            for try await items in stream { lammahs = items }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func listenQattahs(_ uid: String) async {
        do {
            let stream = session.store.listen(Qattah.self, in: FirestorePath.qattahs,
                                              whereArray: "participantIds", contains: uid)
            for try await items in stream { qattahs = items }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func listenPeople(_ uid: String) async {
        do {
            for try await items in session.store.listen(Person.self, in: FirestorePath.people(of: uid)) {
                people = items.sorted { $0.name < $1.name }
            }
        } catch {
            // "Your people" is a nice extra on Home: if it fails, the rest still works.
            people = []
        }
    }

    private func listenUnread(_ uid: String) async {
        do {
            for try await items in session.notifications.listen(for: uid) {
                allNotifications = items
                unreadCount = items.filter { !$0.isRead }.count
                refreshInvitations()
            }
        } catch {
            session.lastError = error.localizedDescription
        }
    }

    // MARK: - What the screen shows

    /// The greeting name, e.g. "Fatima".
    var firstName: String { session.currentUser?.firstName ?? "there" }
    var initials: String { session.currentUser?.initials ?? "?" }

    /// True until all three module lists have answered once (shows the skeleton).
    var isLoading: Bool { jamiyas == nil || lammahs == nil || qattahs == nil }

    /// A new account that is not in any group yet (Figma "Home-NewAccountWelcome").
    var isNewAccount: Bool {
        !isLoading && runningJamiyas.isEmpty && runningLammahs.isEmpty && openQattahs.isEmpty
    }

    private var runningJamiyas: [Jamiya] { (jamiyas ?? []).filter { $0.status != .completed } }
    private var runningLammahs: [Lammah] { (lammahs ?? []).filter { $0.stage != .completed } }
    private var openQattahs: [Qattah] {
        (qattahs ?? []).filter { $0.status == .open || $0.status == .voting }
    }

    /// The small grey line under each module tile: a count, or "Start new" when there is none.
    func tileSubtitle(for module: Module) -> String {
        switch module {
        case .jamiya:
            runningJamiyas.isEmpty ? "Start new" : "\(runningJamiyas.count) in progress"
        case .lammah:
            runningLammahs.isEmpty ? "Start new"
                : "\(runningLammahs.filter { $0.stage != .confirmed }.count) planning"
        case .qattah:
            openQattahs.isEmpty ? "Start new" : "\(openQattahs.count) open"
        }
    }

    // MARK: - Invitations

    private func refreshInvitations() {
        invitations = allNotifications.filter {
            $0.kind == .invitation && !$0.isRead && !answeredIds.contains($0.id)
        }
    }

    /// Accept / Decline on an invitation. For this sprint the answer is recorded on the
    /// notification (marked read, card disappears); joining the group itself is task H4.
    /// Returns the toast text.
    func respond(to invitation: AppNotification, accept: Bool) async -> String {
        answeredIds.insert(invitation.id)
        refreshInvitations()
        if let uid = session.userId {
            do {
                try await session.notifications.markRead(invitation, for: uid)
            } catch {
                session.lastError = error.localizedDescription
            }
        }
        return accept ? "Invitation accepted" : "Invitation declined"
    }

    /// The first people shown as faces (the row scrolls sideways).
    var peoplePreview: [Person] { Array(people.prefix(8)) }

    /// Every running group, newest first, turned into a row for "In progress".
    var activities: [HomeActivity] {
        guard let uid = session.userId else { return [] }
        let rows = runningJamiyas.map { HomeActivity(jamiya: $0, me: uid) }
            + runningLammahs.map { HomeActivity(lammah: $0) }
            + openQattahs.map { HomeActivity(qattah: $0, me: uid) }
        return rows.sorted { $0.createdAt > $1.createdAt }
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
    let badge: String
    let badgeTone: BadgeTone
    let createdAt: Date

    init(jamiya: Jamiya, me uid: String) {
        id = "jamiya-\(jamiya.id)"
        module = .jamiya
        icon = .calendar
        title = jamiya.name
        createdAt = jamiya.createdAt
        let amount = jamiya.monthlyContribution.formatted()
        switch jamiya.status {
        case .waiting:
            subtitle = "\(amount) a month · starts when the host is ready"
            badge = "\(jamiya.memberIds.count) of \(jamiya.memberCount) joined"
            badgeTone = .warning
        case .active, .completed:
            subtitle = "Round \(jamiya.currentRound) of \(jamiya.memberCount) · \(amount) a month"
            let hasPaid = jamiya.paidThisRound[uid] == true
            badge = hasPaid ? "Paid" : "Due"
            badgeTone = hasPaid ? .success : .warning
        }
    }

    init(lammah: Lammah) {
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
        case .dateVote:
            subtitle = "Date vote · \(lammah.dateVotes.count) of \(total) voted"
            badge = "Voting"
            badgeTone = .lammah
        case .venueVote:
            subtitle = "Place vote · \(lammah.venueVotes.count) of \(total) voted"
            badge = "Voting"
            badgeTone = .lammah
        case .confirmed, .completed:
            let date = lammah.confirmedDate?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? "Date set"
            subtitle = "\(date) · \(total) going"
            badge = "Confirmed"
            badgeTone = .success
        }
    }

    init(qattah: Qattah, me uid: String) {
        id = "qattah-\(qattah.id)"
        module = .qattah
        icon = .qattah
        title = qattah.title
        createdAt = qattah.createdAt
        let paidCount = qattah.participantIds.filter { qattah.hasPaid($0) }.count
        let goal = qattah.target ?? qattah.total
        subtitle = "\(qattah.collected.formatted()) of \(goal.formatted()) · \(paidCount) of \(qattah.participantIds.count) paid"
        if qattah.status == .voting {
            badge = "Voting"
            badgeTone = .qattah
        } else if let share = qattah.shares[uid], !qattah.hasPaid(uid) {
            badge = "You owe \(share.formatted())"
            badgeTone = .warning
        } else {
            badge = "Paid"
            badgeTone = .success
        }
    }
}
