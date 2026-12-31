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
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        // The bell may have been counted while the question was on screen.
        if allowed { await AppIconBadge.refresh() }
        return allowed
    }
}

// MARK: - The number on the app icon

/// The red number on Benah's icon: the same count as the bell inside the app (31 Dec).
/// It stays there after leaving Benah. A closed app runs no code, so it can't go up until
/// Benah is opened again.
@MainActor
enum AppIconBadge {
    /// What the bell says now; nil until it has been counted once since Benah opened.
    private(set) static var number: Int?
    /// Gives the number to iOS (it does nothing when notifications are off). Tests replace it.
    static var show: (Int) -> Void = { UNUserNotificationCenter.current().setBadgeCount($0) }

    static func set(_ unread: Int) {
        guard unread != number else { return }
        number = unread
        show(unread)
    }

    /// Shows it again: notifications were just allowed, or Benah came back on screen.
    static func refresh() {
        if let number { show(number) }
    }

    /// Signed out: the next person on this phone never sees this account's number.
    static func clear() {
        number = nil
        show(0)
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

    /// The `referenceId` of "You're now the host", so it is told apart from other Lammah updates.
    static let newLammahHost = "newLammahHost"
    /// The `referenceId` when the host deleted the Lammah, and when it closed because everyone else left.
    static let lammahCancelled = "lammahCancelled"
    static let lammahClosed = "lammahClosed"

    /// Is this one shown on the device, or only in the in-app list?
    static func isShown(_ notification: AppNotification) -> Bool {
        make(for: notification) != nil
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
        case .invitation: "New Qattah invitation"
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
        // The Benah team asks the host to check their group: it pops up (31 Dec, Sarah).
        // Only the title, which names no amount.
        if notification.referenceId == AdminService.hostCheckReference {
            return ("Benah", safe(notification.title))
        }
        if notification.module == .qattah {
            // "Payment due" is also a payment that didn't arrive or was taken back, not only a new Qattah.
            let isAboutAPayment = JamiyaService.paymentId(in: notification.referenceId) != nil
            guard let headline = isAboutAPayment ? "Qattah payment" : qattahHeadline(notification.kind) else { return nil }
            // Moderation (warnings, answers to reports) is private: only in the in-app list.
            if ["A warning from Benah", "We looked at your report"].contains(notification.title) { return nil }
            // An update's body can hold an administrator's reason, so only its title shows.
            let body = notification.kind == .general ? "" : notification.body
            // What happened, then what to do. A part that mentions an amount is left out.
            let parts = [notification.title, body].filter { !$0.isEmpty && safe($0) == $0 }
            return (headline, parts.isEmpty ? hidden : parts.joined(separator: ". "))
        }
        // An administrator closed, cancelled or deleted the group, or removed someone.
        // Only the title: the body can hold the administrator's reason.
        if notification.referenceId == AdminService.adminActionReference, let module = notification.module {
            return ("\(module.displayName) update", safe(notification.title))
        }
        if let event = notification.jamiyaEvent { return (event.headline, safe(notification.title)) }
        // Sent by an app version without `event`. (Its "payment due" ones stay in the list: they
        // can't be told apart from the phone's own reminders.)
        if notification.module == .jamiya, notification.kind == .paymentReceived {
            return ("Payment update", safe(notification.title))
        }
        // The old host left and this person took over: they have things to do now.
        if notification.module == .lammah, notification.referenceId == newLammahHost {
            return ("New Lammah host", safe(notification.title))
        }
        // It isn't happening any more: everyone in it should know, also outside the app.
        if notification.module == .lammah, notification.referenceId == lammahCancelled {
            return ("Lammah cancelled", safe(notification.title))
        }
        if notification.module == .lammah, notification.referenceId == lammahClosed {
            return ("Lammah closed", safe(notification.title))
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
    /// The notification switches in Preferences. Set by MainTabView.
    var allows: (AppNotification) -> Bool = { _ in true }

    /// Jam'iya events that just arrived. One change (a new round) sends several a moment apart:
    /// they wait `gathering` for each other, then only the useful ones are announced.
    private var waiting: [AppNotification] = []
    private var flushTask: Task<Void, Never>?
    static let gathering: Duration = .milliseconds(1500)
    nonisolated static let mostPerJamiya = 2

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
        flushTask?.cancel()
        flushTask = nil
        waiting = []
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        AppIconBadge.clear()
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

    /// One banner: the notification, and how many more of the same it stands for.
    struct Alert: Equatable, Sendable {
        let notification: AppNotification
        var more = 0
        var text: (title: String, body: String)? {
            guard let text = DeviceNotificationContent.make(for: notification) else { return nil }
            return more == 0 ? text : (text.title, "\(text.body), and \(more) more")
        }
        /// Several payments to check: open the Jam'iya, not only one of them.
        var userInfo: [String: String] {
            var info = DeviceNotificationContent.userInfo(for: notification)
            if more > 0, JamiyaService.paymentId(in: notification.referenceId) != nil { info["referenceId"] = "" }
            return info
        }
    }

    /// Jam'iya events that arrived together: the same event once, and the most important
    /// `mostPerJamiya` for each Jam'iya. The rest stay in the in-app list.
    nonisolated static func alerts(for items: [AppNotification]) -> [Alert] {
        var groups: [String] = []
        for item in items where !groups.contains(item.groupId ?? "") { groups.append(item.groupId ?? "") }
        return groups.flatMap { (group: String) -> [Alert] in
            let mine = items.filter { ($0.groupId ?? "") == group }
            let alerts = JamiyaEvent.allCases.compactMap { (event: JamiyaEvent) -> Alert? in
                let same = mine.filter { $0.jamiyaEvent == event }
                return same.first.map { Alert(notification: $0, more: same.count - 1) }
            }
            return Array(alerts.prefix(mostPerJamiya))
        }
    }

    /// The phone's own reminder (JamiyaReminders) already says this. `shown`: ids on the phone from the
    /// last day. `coming`: ids it will show within a day.
    nonisolated static func phoneAlreadySays(_ notification: AppNotification, shown: [String], coming: [String]) -> Bool {
        guard let event = notification.jamiyaEvent, let groupId = notification.groupId else { return false }
        func has(_ ids: [String], _ matches: (String) -> Bool) -> Bool {
            ids.contains { $0.hasPrefix("jamiya-\(groupId)-round-") && matches($0) }
        }
        switch event {
        case .paymentLate: return has(shown + coming) { $0.hasSuffix("-late") }
        case .weeklyDebtReminder: return has(shown + coming) { $0.contains("-debt-") }
        // "Due today" at 9 am: only if it was already shown.
        case .roundStarted, .started: return has(shown) { $0.hasSuffix("-today") }
        default: return false
        }
    }

    private func gather(_ items: [AppNotification]) {
        waiting += items
        guard !waiting.isEmpty, flushTask == nil else { return }
        flushTask = Task { [weak self] in
            // Leaving the app: iOS stops it within seconds, so don't wait.
            if UIApplication.shared.applicationState == .active { try? await Task.sleep(for: Self.gathering) }
            guard let self, !Task.isCancelled else { return }
            let items = self.waiting
            self.waiting = []
            self.flushTask = nil
            await self.announceEvents(items)
        }
    }

    private func announceEvents(_ items: [AppNotification]) async {
        let center = UNUserNotificationCenter.current()
        let now = Date.now, day: TimeInterval = 24 * 3600
        let shown = await center.deliveredNotifications().filter { now.timeIntervalSince($0.date) < day }.map(\.request.identifier)
        let coming = await center.pendingNotificationRequests().filter {
            ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate().map { $0.timeIntervalSince(now) < day } ?? false
        }.map(\.identifier)
        guard userId != nil else { return } // signed out meanwhile
        for alert in Self.alerts(for: items.filter { !Self.phoneAlreadySays($0, shown: shown, coming: coming) }) {
            await show(alert, badge: nil)
        }
    }

    private func show(_ alert: Alert, badge: Int?) async {
        guard let text = alert.text else { return }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.badge = badge.map { NSNumber(value: $0) } // nil: leaves it as it is
        content.threadIdentifier = alert.notification.groupId ?? "benah"
        content.userInfo = alert.userInfo
        // The notification's id as the request id: the same one is never shown twice.
        try? await UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: alert.notification.id, content: content, trigger: nil))
    }

    private func handle(_ items: [AppNotification], userId: String, isFirstSnapshot: Bool) async {
        let unread = items.filter { !$0.isRead }.count
        let seen = Self.seen(for: userId)
        let announce = Self.toAnnounce(items, seen: seen, isFirstSnapshot: isFirstSnapshot)
            .filter { !isMuted($0.groupId ?? "") }   // no alerts from muted groups
            .filter(allows)                          // or ones switched off in Preferences
        Self.remember(items.map(\.id), for: userId)
        AppIconBadge.set(unread)
        guard await NotificationPermission.isAllowed(), self.userId == userId else { return } // signed out meanwhile
        gather(announce.filter { $0.jamiyaEvent != nil })
        for notification in announce where notification.jamiyaEvent == nil {
            await show(Alert(notification: notification), badge: unread)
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
    /// A tapped administrator banner: AdminRootView opens what it's about.
    var pendingAdmin: AdminLink?
    /// A debt notification: once that Jam'iya is open, go straight to Money owed.
    var pendingMoneyOwedJamiyaId: String?
    /// A payment to check: once that Jam'iya is open, open the payment. Forgotten after a minute.
    var pendingPayment: PaymentLink?

    struct PaymentLink: Equatable {
        let jamiyaId: String
        let paymentId: String
        var tappedAt = Date.now
        var isFresh: Bool { Date.now.timeIntervalSince(tappedAt) < 60 }
    }

    func rememberPayment(_ reference: String?, in jamiyaId: String) {
        pendingPayment = JamiyaService.paymentId(in: reference).map { PaymentLink(jamiyaId: jamiyaId, paymentId: $0) }
    }

    static func isSwap(_ kind: AppNotification.Kind?) -> Bool {
        switch kind {
        case .swapRequest, .swapAccepted, .swapDeclined, .swapCancelled: true
        default: false
        }
    }

    func open(userInfo: [AnyHashable: Any]) {
        // An administrator's banner isn't about a group of theirs.
        if let kind = (userInfo["adminKind"] as? String).flatMap(AdminNotice.Kind.init(rawValue:)) {
            let reportId = userInfo["reportId"] as? String ?? ""
            pendingAdmin = AdminLink(kind: kind, reportId: reportId.isEmpty ? nil : reportId)
            return
        }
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
        if module == .jamiya { rememberPayment(userInfo["referenceId"] as? String, in: groupId) }
        // Older device notifications have no module: they were all Jam'iya ones.
        route(module: module ?? .jamiya, groupId: groupId)
    }

    func open(_ notification: AppNotification) {
        guard let module = notification.module, let groupId = notification.groupId, !groupId.isEmpty
        else { return }
        if module == .jamiya && Self.isSwap(notification.kind) { pendingTurnsJamiyaId = groupId }
        if module == .jamiya && notification.referenceId == JamiyaService.moneyOwedReference { pendingMoneyOwedJamiyaId = groupId }
        if module == .jamiya { rememberPayment(notification.referenceId, in: groupId) }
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
