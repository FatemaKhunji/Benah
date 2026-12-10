// JamiyaReminders.swift
// Phone notifications (local, no server needed) the day before a Jam'iya payment is due.
//
// 📘 Learning note
// A *local* notification is scheduled by the app on this phone with UserNotifications.
// iOS shows it at the chosen time even if the app is closed. The first time, iOS asks
// the person for permission; if they say no, nothing is scheduled.
// (Task H3 · Local reminders can reuse this for Lammah and Qattah.)

import Foundation
import UserNotifications

enum JamiyaReminders {
    /// Schedules "due tomorrow" for my unpaid contribution this round (replaces any earlier one).
    static func scheduleDueReminder(for jamiya: Jamiya) async {
        let center = UNUserNotificationCenter.current()
        let id = identifier(jamiya.id, round: jamiya.currentRound)
        // 6 pm Bahrain time on the day before the due day (an exact moment, so it fires
        // at the right time even if the phone is in another time zone).
        let fireDate = jamiya.dueDayStart(ofRound: jamiya.currentRound).addingTimeInterval(-6 * 3600)
        guard fireDate > .now else { return }

        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(jamiya.name): payment due tomorrow"
        content.body = "Your \(jamiya.monthlyContribution.formatted()) for round \(jamiya.currentRound) is due tomorrow."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fireDate.timeIntervalSinceNow), repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        try? await center.add(request)
    }

    /// Call after paying, so the reminder doesn't fire.
    static func cancelDueReminder(for jamiya: Jamiya) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [identifier(jamiya.id, round: jamiya.currentRound)])
    }

    private static func identifier(_ jamiyaId: String, round: Int) -> String {
        "jamiya-\(jamiyaId)-round-\(round)-due"
    }
}
