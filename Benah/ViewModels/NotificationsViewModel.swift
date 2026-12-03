// NotificationsViewModel.swift
// Task H2 – In-app notifications list (Fatima Alrafaei).
//
// Reads users/{uid}/notifications live through the shared NotificationService (F7),
// so a notification sent by any teammate's feature appears here within a second.
//
// What the screen can do:
//   • filter by module (All / Jam'iya / Lammah / Qattah)   → `filter`
//   • split the list into "Today" and "Earlier"             → `sections`
//   • mark one as read when it's tapped                      → `open(_:)`
//   • "Mark all as read"                                      → `markAllRead()`
//   • Approve / Decline buttons on join requests and invitations → `respond(to:accept:)`
//
// 📘 Learning note: unread badge
// The Home bell and this screen both listen to the same Firestore folder. When we
// set `isRead = true` here, Firestore tells Home's listener too, so the red badge
// on the bell goes down without any extra code.

import Foundation
import Observation

@Observable
@MainActor
final class NotificationsViewModel {
    /// The segmented control at the top. `nil` = "All".
    var filter: Module?

    private(set) var state: LoadState<[AppNotification]> = .loading
    /// Requests/invitations the user already answered in this session (hides the buttons).
    private(set) var answeredIds: Set<String> = []

    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    // MARK: - Loading

    func start() async {
        guard let uid = session.userId else {
            state = .failed("You're not signed in.")
            return
        }
        do {
            for try await items in session.notifications.listen(for: uid) {
                state = .from(items) // NotificationService already sorts newest first
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: - What the screen shows

    var all: [AppNotification] { state.value ?? [] }

    var unreadCount: Int { all.filter { !$0.isRead }.count }

    /// Notifications that match the selected segment.
    var filtered: [AppNotification] {
        guard let filter else { return all }
        return all.filter { $0.module == filter }
    }

    struct Section: Identifiable {
        let title: String
        let items: [AppNotification]
        var id: String { title }
    }

    /// "Today" and "Earlier", like the Figma screen. Empty sections are left out.
    var sections: [Section] {
        let calendar = Calendar.current
        let today = filtered.filter { calendar.isDateInToday($0.createdAt) }
        let earlier = filtered.filter { !calendar.isDateInToday($0.createdAt) }
        return [Section(title: "Today", items: today), Section(title: "Earlier", items: earlier)]
            .filter { !$0.items.isEmpty }
    }

    /// Does this notification need an Approve/Accept + Decline answer?
    func needsAnswer(_ notification: AppNotification) -> Bool {
        (notification.kind == .joinRequest || notification.kind == .invitation)
            && !notification.isRead          // answered on Home, or opened already
            && !answeredIds.contains(notification.id)
    }

    /// The grey line under the title: the body, then the time ("9:12 am" or "Yesterday · 6:30 pm").
    func detailLine(for notification: AppNotification) -> String {
        let time = notification.createdAt.formatted(date: .omitted, time: .shortened).lowercased()
        let calendar = Calendar.current
        let when: String
        if calendar.isDateInToday(notification.createdAt) {
            when = time
        } else if calendar.isDateInYesterday(notification.createdAt) {
            when = "Yesterday · \(time)"
        } else {
            when = notification.createdAt.formatted(.dateTime.day().month(.abbreviated)) + " · \(time)"
        }
        return notification.body.isEmpty ? when : "\(notification.body) · \(when)"
    }

    // MARK: - Actions

    /// Called when a notification is tapped: marks it as read.
    func open(_ notification: AppNotification) async {
        guard let uid = session.userId else { return }
        do {
            try await session.notifications.markRead(notification, for: uid)
        } catch {
            session.lastError = error.localizedDescription
        }
    }

    /// "Mark all as read". Returns false if it failed (the view shows a toast).
    @discardableResult
    func markAllRead() async -> Bool {
        guard let uid = session.userId else { return false }
        do {
            try await session.notifications.markAllRead(for: uid)
            return true
        } catch {
            session.lastError = error.localizedDescription
            return false
        }
    }

    /// Approve / Accept or Decline on a join request or invitation.
    ///
    /// For this sprint the answer is recorded on the notification (it is marked as read
    /// and the buttons disappear). Updating the group itself (adding the member, the
    /// "Request approved" screens) is task H4, which will call into here.
    /// Returns the toast text to show.
    func respond(to notification: AppNotification, accept: Bool) async -> String {
        answeredIds.insert(notification.id)
        await open(notification)
        switch (notification.kind, accept) {
        case (.joinRequest, true): return "Request approved"
        case (.joinRequest, false): return "Request declined"
        case (_, true): return "Invitation accepted"
        case (_, false): return "Invitation declined"
        }
    }
}
