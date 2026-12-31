// AdminNotifications.swift
// Banners on an administrator's phone (Sarah Aljannusani, 31 Dec).
//
// Members get their banners from LocalNotifier, which listens to users/{uid}/notifications.
// An administrator has no such list: their bell and "Needs you" are worked out from the
// reports, the announcements and the pauses. So this listens to the same data and shows the
// same iOS banner for what an admin has to act on:
//   • a new report, appeal or question from a member (they're in Needs you)
//   • for the super admin: another admin asks for a longer or wider pause
//   • a pause that ended, to check that the feature really works again
// What's only information goes to the bell without a banner: another admin paused something,
// and, unless switched off in Profile → Preferences, another admin resolved something or an
// announcement ended.
//
// The app icon shows the same number as the bell on the Overview (AppIconBadge).
//
// Like the members' banners: only while Benah is running (see DeviceNotifications.swift).
// Lock-screen safe: no amounts, no member names, and never what a question says.

import Foundation
import UserNotifications

/// A tapped admin banner: what it was about. AdminRootView opens the right place.
struct AdminLink: Equatable, Sendable {
    let kind: AdminNotice.Kind
    var reportId: String? = nil
}

/// One banner on an administrator's phone.
struct AdminAlert: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let body: String
    let link: AdminLink

    /// Only notices this recent are announced (older ones stay in the bell and Needs you).
    static let freshness: TimeInterval = 10 * 60

    /// Reports, appeals and questions nobody has taken yet. The bell leaves them out because
    /// they're in Needs you, but they're what an admin most wants to hear about.
    static func newItems(_ reports: [Report], me: String) -> [AdminNotice] {
        reports.filter { $0.status == .open && $0.handlerId == nil && $0.reporterId != me }.map { r in
            if r.isAsk {
                return AdminNotice(kind: .newQuestion, date: r.createdAt, title: "New question",
                                   detail: "A member asked the Benah team a question", reportId: r.id)
            }
            if r.isAppeal {
                return AdminNotice(kind: .newAppeal, date: r.createdAt, title: "New appeal",
                                   detail: "A restricted member is making an appeal", reportId: r.id)
            }
            let place = r.groupName ?? r.module?.displayName
            return AdminNotice(kind: .newReport, date: r.createdAt, title: "New report",
                               detail: [r.reason, place].compactMap { $0 }.joined(separator: " · "), reportId: r.id)
        }
    }

    /// The same notice always has the same key. (AdminNotice.id can change: its text counts the
    /// reports since a pause, or says when a pause now ends.)
    static func key(_ notice: AdminNotice) -> String {
        let about = notice.reportId ?? notice.module?.rawValue
            ?? (notice.kind == .announcementEnded ? notice.detail : notice.title)
        return "admin-\(notice.kind.rawValue)-\(about)-\(Int(notice.date.timeIntervalSince1970))"
    }

    /// Recent and not announced before, newest first.
    static func toAnnounce(_ notices: [AdminNotice], seen: Set<String>, now: Date = .now) -> [AdminNotice] {
        notices.filter { now.timeIntervalSince($0.date) < freshness && !seen.contains(key($0)) }
            .sorted { $0.date > $1.date }
    }

    /// Someone is waiting for an admin, so it pops up. The rest is only in the bell.
    static func needsAnAdmin(_ notice: AdminNotice) -> Bool {
        switch notice.kind {
        case .newReport, .newAppeal, .newQuestion: true
        case .pauseByAdmin: notice.asks
        case .pauseEnded: true   // someone should check that the feature really works again
        case .resolved, .announcementEnded: false
        }
    }

    /// One banner for each kind, so several reports at once don't flood the screen.
    static func alerts(for notices: [AdminNotice]) -> [AdminAlert] {
        var kinds: [AdminNotice.Kind] = []
        for notice in notices where !kinds.contains(notice.kind) { kinds.append(notice.kind) }
        return kinds.compactMap { kind in
            let same = notices.filter { $0.kind == kind }
            guard let first = same.first else { return nil }
            // A resolved line's detail can be a member's question, so only its title shows.
            let text = DeviceNotificationContent.safe(kind == .resolved ? "Tap to see it" : first.detail)
            return AdminAlert(id: key(first),
                              title: DeviceNotificationContent.safe(first.title),
                              body: same.count == 1 ? text : "\(text), and \(same.count - 1) more",
                              // Several: open the list, not only one of them.
                              link: AdminLink(kind: kind, reportId: same.count == 1 ? first.reportId : nil))
        }
    }
}

/// Listens while an administrator is signed in. AdminRootView runs it in a `.task`, so it stops
/// by itself when they sign out.
@MainActor
final class AdminNotifier {
    private let store: DataStore
    private let me: String
    private let superAdmin: Bool
    /// False once this admin has signed out, so their number never comes back on the icon.
    private let isSignedIn: @MainActor () -> Bool
    private var reports: [Report] = []
    /// Until the reports have loaded, the bell's number isn't known.
    private var hasReports = false
    private var announcements: [Announcement] = []

    init(store: DataStore, me: String, superAdmin: Bool, isSignedIn: @escaping @MainActor () -> Bool) {
        self.store = store
        self.me = me
        self.superAdmin = superAdmin
        self.isSignedIn = isSignedIn
    }

    func run() async {
        async let reports: Void = listenToReports()
        async let announcements: Void = listenToAnnouncements()
        async let clock: Void = checkEveryFewSeconds()
        _ = await (reports, announcements, clock)
    }

    private func listenToReports() async {
        do {
            for try await items in store.listen(Report.self, in: FirestorePath.reports) {
                reports = items
                hasReports = true
                await announce()
            }
        } catch {}
    }

    private func listenToAnnouncements() async {
        do {
            for try await items in store.listen(Announcement.self, in: FirestorePath.announcements) {
                announcements = items
                await announce()
            }
        } catch {}
    }

    /// A pause or an announcement ends because time passes, not because something was saved.
    /// This also picks up pauses, which FeatureFlags listens to.
    private func checkEveryFewSeconds() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { await announce() }
        }
    }

    private func announce() async {
        let bell = AdminNeedsYou.notices(reports: reports, announcements: announcements, me: me,
                                         features: FeatureFlags.shared.status, superAdmin: superAdmin)
            .filter { AdminNoticePrefs.wants($0.kind) }
        if hasReports, isSignedIn(), !Task.isCancelled {
            AppIconBadge.set(AdminNeedsYou.unseenCount(bell, seenAt: AdminNoticesSeen.get(me)))
        }
        let fresh = AdminAlert.toAnnounce(AdminAlert.newItems(reports, me: me) + bell.filter(AdminAlert.needsAnAdmin),
                                          seen: Self.seen(for: me))
        guard !fresh.isEmpty else { return }
        // Remembered before anything waits, so two updates close together never say it twice.
        Self.remember(fresh.map(AdminAlert.key), for: me)
        guard await NotificationPermission.isAllowed(), !Task.isCancelled else { return }
        for alert in AdminAlert.alerts(for: fresh) {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.threadIdentifier = "admin"
            content.userInfo = ["adminKind": alert.link.kind.rawValue, "reportId": alert.link.reportId ?? ""]
            try? await UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
        }
    }

    // What was already announced, per admin, kept across launches (last 300).
    private static func storageKey(_ me: String) -> String { "adminNotifier.seen.\(me)" }
    private static func seen(for me: String) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: storageKey(me)) ?? [])
    }
    private static func remember(_ keys: [String], for me: String) {
        let all = (UserDefaults.standard.stringArray(forKey: storageKey(me)) ?? []) + keys
        UserDefaults.standard.set(Array(all.suffix(300)), forKey: storageKey(me))
    }
}
