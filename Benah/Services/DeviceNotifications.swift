// DeviceNotifications.swift
// Notifications on the device itself (banners, sounds, the app icon badge).
//
// 📘 Learning note: LOCAL vs REMOTE notifications
//  • LOCAL (works today, free Apple account): while Benah is running, it listens to
//    users/{uid}/notifications. When a new one arrives (an invitation, a reminder, a swap
//    request or answer) it asks iOS to show a banner. In the background iOS suspends the
//    app after a short while, and a closed app runs no code, so nothing is shown then.
//  • REMOTE push (prepared, NOT active): Apple delivers it even when the app is closed.
//    It needs a paid Apple Developer account, an APNs key in Firebase and the Cloud
//    Function in functions/ (see docs/remote-push/README.md). Until then `pushToken` in
//    users/{uid}/devices/{deviceId} stays empty.
// The in-app list (bell on Home) always works; device notifications are an extra.

import Foundation
import UserNotifications
import UIKit
import Observation

// MARK: - Permission

enum NotificationPermission {
    static func isAllowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }

    /// Shows the iOS pop-up only if the person was never asked. Called at moments where
    /// notifications clearly help: after creating, joining or accepting a Jam'iya, or
    /// asking for a swap (not at first launch).
    @discardableResult
    static func requestIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else {
            return await isAllowed()
        }
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
}

// MARK: - What a device notification may show

/// Lock-screen safe text: a short headline per kind and the notification's title,
/// never amounts (those stay inside the app).
enum DeviceNotificationContent {
    /// The Jam'iya kinds shown on the device (everything still appears in the in-app list).
    /// Qattah has its own list in `qattahHeadline`.
    static let kinds: Set<AppNotification.Kind> = [
        .invitation, .invitationReminder, .reminder, .swapRequest, .swapAccepted, .swapDeclined, .swapCancelled,
    ]

    /// Is this one shown on the device, or only in the in-app list?
    static func isShown(_ notification: AppNotification) -> Bool {
        if isFromBenahTeam(notification) { return true }
        return notification.module == .qattah ? make(for: notification) != nil : kinds.contains(notification.kind)
    }

    /// A message from the Benah team: a report's outcome, a warning, an appeal's decision,
    /// a restriction, or an answer to a question (task X2/X3, Sarah).
    static func isFromBenahTeam(_ notification: AppNotification) -> Bool {
        notification.referenceId == AdminService.adminMessageReference
            || notification.referenceId == "question"
            || notification.kind == .accountLimited || notification.kind == .accountRestored
    }

    /// The headline of a Qattah notification; nil = only in the in-app list.
    private static func qattahHeadline(_ kind: AppNotification.Kind) -> String? {
        switch kind {
        case .paymentDue: "New Qattah"
        case .reminder: "Qattah reminder"
        case .paymentReceived: "Qattah payment"
        case .general: "Qattah update" // closed, fully paid, or a note from an administrator
        default: nil
        }
    }

    static func make(for notification: AppNotification) -> (title: String, body: String)? {
        // Moderation is private: the banner only says there's a message, never what it says.
        if isFromBenahTeam(notification) {
            return ("Benah", "You have a message from the Benah team. Open Benah to read it.")
        }
        if notification.module == .qattah {
            guard let headline = qattahHeadline(notification.kind) else { return nil }
            // Moderation (warnings, answers to reports) is private: only in the in-app list.
            if ["A warning from Benah", "We looked at your report"].contains(notification.title) { return nil }
            // An update's body can hold an administrator's reason, so only its title shows.
            let body = notification.kind == .general ? "" : notification.body
            // What happened, then what to do. A part that mentions an amount is left out.
            let parts = [notification.title, body].filter { !$0.isEmpty && safe($0) == $0 }
            return (headline, parts.isEmpty ? hidden : parts.joined(separator: ". "))
        }
        guard kinds.contains(notification.kind) else { return nil }
        // A Lammah invitation also says what it is about (the description opens its body).
        if notification.kind == .invitation && notification.module == .lammah {
            return ("New Lammah invitation", safe(notification.title) + "\n" + safe(notification.body))
        }
        // A reminder also says what it's asking for, and never shows amounts.
        if notification.kind == .reminder {
            let lines = [safe(notification.title), safe(notification.body)].filter { !$0.isEmpty }
            return ("Reminder", lines.count == 2 && lines[0] == lines[1] ? lines[0] : lines.joined(separator: "\n"))
        }
        let headline: String
        switch notification.kind {
        // Named after the group's own module: Lammah sends invitations too.
        case .invitation: headline = notification.module.map { "New \($0.displayName) invitation" } ?? "New invitation"
        case .invitationReminder: headline = "Invitation reminder"
        case .swapRequest: headline = "Turn swap request"
        case .swapAccepted: headline = "Turn swap accepted"
        case .swapDeclined: headline = "Turn swap declined"
        case .swapCancelled: headline = "Turn swap cancelled"
        default: headline = "Benah"
        }
        return (headline, safe(notification.title))
    }

    private static let hidden = "Open Benah to see the details."

    /// Replaces any text that mentions money with a neutral line.
    static func safe(_ text: String) -> String {
        let money = #"(BHD|BD)\s?[0-9]|[0-9]+\.[0-9]{3}|\bBHD\b|\bdinar"#
        if text.range(of: money, options: [.regularExpression, .caseInsensitive]) != nil {
            return hidden
        }
        return text
    }

    static func userInfo(for notification: AppNotification) -> [String: String] {
        ["notificationId": notification.id, "kind": notification.kind.rawValue,
         "module": notification.module?.rawValue ?? "", "groupId": notification.groupId ?? "",
         "referenceId": notification.referenceId ?? ""]
    }
}

// MARK: - Local notifications while the app runs

@MainActor
final class LocalNotifier {
    static let shared = LocalNotifier()

    private var task: Task<Void, Never>?
    private var userId: String?
    /// Only notifications this recent are shown (older ones stay in the in-app list).
    static let freshness: TimeInterval = 10 * 60

    /// Asks whether the signed-in person muted a group. Set by MainTabView.
    var isMuted: (String) -> Bool = { _ in false }

    /// Starts listening for this account (once; calling again for the same account does nothing).
    func start(userId: String, notifications: NotificationService) {
        guard self.userId != userId || task == nil else { return }
        stop()
        self.userId = userId
        task = Task { [weak self] in
            var isFirst = true
            do {
                for try await items in notifications.listen(for: userId) {
                    guard let self, !Task.isCancelled else { return }
                    await self.handle(items, userId: userId, isFirstSnapshot: isFirst)
                    isFirst = false
                }
            } catch {}
        }
    }

    /// Signing out: stop, clear the badge and the shown banners of that account.
    func stop() {
        task?.cancel()
        task = nil
        userId = nil
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0)
    }

    /// Which notifications to announce. Pure, so it can be tested: unread, not announced
    /// before (by id), a device-worthy kind, recent, and never the backlog of a first launch.
    nonisolated static func toAnnounce(_ items: [AppNotification], seen: Set<String>, isFirstSnapshot: Bool,
                           now: Date = .now) -> [AppNotification] {
        if isFirstSnapshot && seen.isEmpty { return [] }
        return items.filter {
            !$0.isRead && !seen.contains($0.id) && DeviceNotificationContent.isShown($0)
                && now.timeIntervalSince($0.createdAt) < freshness
        }
    }

    private func handle(_ items: [AppNotification], userId: String, isFirstSnapshot: Bool) async {
        let center = UNUserNotificationCenter.current()
        let unread = items.filter { !$0.isRead }.count
        let seen = Self.seen(for: userId)
        let announce = Self.toAnnounce(items, seen: seen, isFirstSnapshot: isFirstSnapshot)
            .filter { !isMuted($0.groupId ?? "") }   // no alerts from muted groups
        Self.remember(items.map(\.id), for: userId)
        guard await NotificationPermission.isAllowed() else { return }
        try? await center.setBadgeCount(unread)
        for notification in announce {
            guard let text = DeviceNotificationContent.make(for: notification) else { continue }
            let content = UNMutableNotificationContent()
            content.title = text.title
            content.body = text.body
            content.sound = .default
            content.badge = NSNumber(value: unread)
            content.threadIdentifier = notification.groupId ?? "benah"
            content.userInfo = DeviceNotificationContent.userInfo(for: notification)
            // The notification's id as the request id: the same one is never shown twice.
            try? await center.add(UNNotificationRequest(identifier: notification.id, content: content, trigger: nil))
        }
    }

    // Ids already announced or seen, per account, kept across launches (last 300).
    private static func key(_ userId: String) -> String { "localNotifier.seen.\(userId)" }
    static func seen(for userId: String) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key(userId)) ?? [])
    }
    private static func remember(_ ids: [String], for userId: String) {
        var all = UserDefaults.standard.stringArray(forKey: key(userId)) ?? []
        let known = Set(all)
        all += ids.filter { !known.contains($0) }
        UserDefaults.standard.set(Array(all.suffix(300)), forKey: key(userId))
    }
}

// MARK: - Opening the right screen

/// Tapping a device notification (or an in-app one) opens the group it is about.
/// MainTabView switches to that module's tab; JamiyaHomeView / LammahHomeView / QattahHomeView
/// open the group.
/// (A Jam'iya invitation still opens the Jam'iya, where Accept / Decline are shown.
/// A Qattah needs no accepting: being added is enough, so it opens straight away.)
@Observable
@MainActor
final class NotificationRouter {
    static let shared = NotificationRouter()
    /// The Jam'iya to open; cleared once opened.
    var pendingJamiyaId: String?
    /// The Lammah to open; cleared once opened.
    var pendingLammahId: String?
    /// A tapped Lammah reminder, so it's checked first ("You've already done this", deleted…)
    /// exactly as when it's tapped in the Notifications list.
    var pendingLammahReminder: AppNotification?
    /// The Qattah to open; cleared once opened.
    var pendingQattahId: String?
    /// A swap notification: once that Jam'iya is open, go straight to Turns & swaps.
    var pendingTurnsJamiyaId: String?
    /// A "Benah Team replied" notification: open Profile → Your questions.
    var pendingQuestions = false
    /// A debt notification: once that Jam'iya is open, go straight to Money owed.
    var pendingMoneyOwedJamiyaId: String?

    static func isSwap(_ kind: AppNotification.Kind?) -> Bool {
        switch kind {
        case .swapRequest, .swapAccepted, .swapDeclined, .swapCancelled: true
        default: false
        }
    }

    func open(userInfo: [AnyHashable: Any]) {
        guard let groupId = userInfo["groupId"] as? String, !groupId.isEmpty else { return }
        let module = (userInfo["module"] as? String).flatMap(Module.init(rawValue:))
        let kind = (userInfo["kind"] as? String).flatMap(AppNotification.Kind.init(rawValue:))
        if Self.isSwap(kind) { pendingTurnsJamiyaId = groupId }
        if module == .lammah && kind == .reminder {
            pendingLammahReminder = AppNotification(
                id: userInfo["notificationId"] as? String ?? "", kind: .reminder, module: .lammah,
                title: "", body: "", groupId: groupId, referenceId: userInfo["referenceId"] as? String)
        }
        if userInfo["referenceId"] as? String == JamiyaService.moneyOwedReference { pendingMoneyOwedJamiyaId = groupId }
        // Older device notifications have no module: they were all Jam'iya ones.
        route(module: module ?? .jamiya, groupId: groupId)
    }

    func open(_ notification: AppNotification) {
        guard let module = notification.module, let groupId = notification.groupId, !groupId.isEmpty
        else { return }
        if module == .jamiya && Self.isSwap(notification.kind) { pendingTurnsJamiyaId = groupId }
        if module == .jamiya && notification.referenceId == JamiyaService.moneyOwedReference { pendingMoneyOwedJamiyaId = groupId }
        route(module: module, groupId: groupId)
    }

    private func route(module: Module, groupId: String) {
        switch module {
        case .jamiya: pendingJamiyaId = groupId
        case .lammah: pendingLammahId = groupId
        case .qattah: pendingQattahId = groupId
        }
    }
}

// MARK: - This device, for remote push later

/// users/{uid}/devices/{deviceId}: one document per signed-in device. Several devices per
/// account are fine. Removed when the person signs out on that device. `pushToken` is filled
/// in only once remote push is enabled (docs/remote-push); only the owner can read it.
enum DeviceRegistry {
    static var deviceId: String {
        let key = "benah.deviceId"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    /// Filled in by the remote-push setup when it's enabled; nil today.
    nonisolated(unsafe) static var pushToken: String?

    static func register(userId: String, store: DataStore) async {
        let device = RegisteredDevice(id: deviceId, pushToken: pushToken,
                                      notificationsAllowed: await NotificationPermission.isAllowed(),
                                      appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        try? await store.writeTogether([BatchWrite(path: FirestorePath.device(userId, deviceId), value: device,
                                                   serverTimeFields: ["updatedAt"])])
    }

    /// Removes this device from the account (waits up to 3 seconds, so signing out
    /// offline never hangs; the rules then stop anyone else from reading it anyway).
    static func unregister(userId: String, store: DataStore) async {
        let path = FirestorePath.device(userId, deviceId)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = Once()
            Task { try? await store.delete(at: path); once.run { continuation.resume() } }
            Task { try? await Task.sleep(for: .seconds(3)); once.run { continuation.resume() } }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func run(_ body: () -> Void) {
            lock.lock(); defer { lock.unlock() }
            guard !done else { return }
            done = true
            body()
        }
    }
}

/// After creating, joining or accepting: records this device's notification answer.
/// The iOS pop-up itself is shown once after sign-up (PermissionsView), never mid-flow.
@MainActor
func askForNotificationsAtMeaningfulMoment(_ session: AppSession) async {
    if let uid = session.userId { await DeviceRegistry.register(userId: uid, store: session.store) }
}
