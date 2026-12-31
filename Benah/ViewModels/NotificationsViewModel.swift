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
//   • delete the selected ones, or all of them                → `delete(_:)`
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
                // Full names for the initials in the rows.
                let senders = Set(items.filter(\.isAboutAPerson).compactMap(\.fromUserId))
                if !senders.isEmpty { Task { await MemberNames.shared.load(Array(senders), from: session.store) } }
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
        let calendar = BenahTime.calendar
        let today = filtered.filter { calendar.isDateInToday($0.createdAt) }
        let earlier = filtered.filter { !calendar.isDateInToday($0.createdAt) }
        return [Section(title: "Today", items: today), Section(title: "Earlier", items: earlier)]
            .filter { !$0.items.isEmpty }
    }

    /// The grey line under the title: the body, then the time ("9:12 am" or "Yesterday · 6:30 pm").
    func detailLine(for notification: AppNotification) -> String {
        let time = notification.createdAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened).inBahrain).lowercased()
        let calendar = BenahTime.calendar
        let when: String
        if calendar.isDateInToday(notification.createdAt) {
            when = time
        } else if calendar.isDateInYesterday(notification.createdAt) {
            when = "Yesterday · \(time)"
        } else {
            when = notification.createdAt.formatted(Date.FormatStyle.dateTime.day().month(.abbreviated).inBahrain) + " · \(time)"
        }
        return notification.body.isEmpty ? when : "\(notification.body) · \(when)"
    }

    // MARK: - Actions

    /// Deletes these notifications. Returns false if it failed (the view shows a toast).
    func delete(_ ids: Set<String>) async -> Bool {
        guard let uid = session.userId else { return false }
        do {
            try await session.notifications.delete(Array(ids), for: uid)
            return true
        } catch {
            session.lastError = error.localizedDescription
            return false
        }
    }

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
}

// MARK: - Whose initials a row shows

extension AppNotification {
    /// Someone joined or paid. Never a decision from Benah's team, which was sent by an admin.
    var isAboutAPerson: Bool {
        [.joinRequest, .paymentReceived].contains(kind)
            && !AdminService.isBenahTeamMessage(self) && !isPaymentDecision
    }

    /// What Benah's team decided about a payment. The sender is the admin, whose name and initials
    /// members never see. Found by the title, so the ones already sent count too.
    private var isPaymentDecision: Bool {
        title.hasPrefix("Benah's team") || title.hasSuffix("payment was changed to not paid")
    }

    /// The sender's full name. Until it's loaded, or in old notifications without a sender: the
    /// full name some titles start with. nil shows the module's icon.
    func personName(in names: [String: String]) -> String? {
        guard isAboutAPerson else { return nil }
        if let fromUserId, let name = names[fromUserId] { return name }
        // "Sara recorded a payment" has only a first name, so it's not in this list.
        return [" wants to join ", " paid for ", " marked you as paid "].lazy
            .compactMap { title.range(of: $0) }.first
            .map { String(title[..<$0.lowerBound]) }
    }
}
