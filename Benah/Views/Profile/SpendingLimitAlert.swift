// SpendingLimitAlert.swift
// Tells the person when they are close to their monthly limit (80%) and when they reach it.
// It is a notification on this phone, sent at most once per level per month.
//
// 📘 Learning note: why we remember what was already sent
// The check runs after payments and when Payment history opens. Without a memory it would
// send the same notification again each time. We save one number per person and month:
// 0 = nothing sent, 80 = the warning, 100 = the limit reached.
// When a payment is taken back and the total drops, the number drops too, so reaching
// the level again is announced again.

import Foundation
import UserNotifications

@MainActor
enum SpendingLimitAlert {
    /// After a payment: loads every payment (Qattah, Lammah and Jam'iya), then checks.
    static func check(session: AppSession) async {
        await PaymentHistoryViewModel(session: session).load() // it checks once the payments are in
    }

    /// Looks at this month's total and sends a notification if a new level was reached.
    static func check(history: PaymentHistory, session: AppSession) async {
        guard let uid = session.userId, let limit = session.currentUser?.monthlyLimit, limit > .zero else { return }
        let spent = history.total(inMonthOf: .now)
        let percent = Double(spent.fils) / Double(limit.fils) * 100
        let level = percent >= 100 ? 100 : percent >= 80 ? 80 : 0

        let key = "spendingLimit.level.\(uid).\(PaymentHistory.monthStart(of: .now).timeIntervalSince1970)"
        let sent = UserDefaults.standard.integer(forKey: key)
        if sent != level { UserDefaults.standard.set(level, forKey: key) }
        guard level > sent else { return }

        // No amounts: they would show on the lock screen.
        if level == 100 {
            await send(title: "You reached your monthly limit", body: "Open Payment history to see this month.",
                       session: session, uid: uid)
        } else {
            await send(title: "You are close to your monthly limit", body: "You have used 80% of it this month.",
                       session: session, uid: uid)
        }
    }

    private static func send(title: String, body: String, session: AppSession, uid: String) async {
        // In the Notifications list inside Benah. Needs the rule for notifications to yourself;
        // until the team adds it, this is refused and only the iPhone notification shows.
        try? await session.notifications.send(to: [uid], kind: .general, module: nil,
                                              title: title, body: body, from: uid)
        // On the iPhone itself (banner and lock screen), unless it's off in Preferences.
        guard session.currentUser?.wantsNotifications(about: .monthlyLimit) ?? true else { return }
        guard await NotificationPermission.requestIfNeeded() else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
