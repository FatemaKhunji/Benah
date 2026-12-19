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

        // Asked once after sign-up (PermissionsView); never pop up from here.
        guard await NotificationPermission.isAllowed() else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(jamiya.name): payment due tomorrow"
        content.body = "Your \(jamiya.monthlyContribution.formatted()) for round \(jamiya.currentRound) is due tomorrow."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fireDate.timeIntervalSinceNow), repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        try? await center.add(request)
    }

    /// Host only: 9 am (Bahrain) on the start day, if places are still open then, tells the
    /// host it can't start and opens the Jam'iya (to pick a new date). Rescheduled whenever
    /// the date or the members change; removed once everyone has joined.
    static func scheduleStartCheck(for jamiya: Jamiya) async {
        let center = UNUserNotificationCenter.current()
        let id = "jamiya-\(jamiya.id)-start-check"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard jamiya.status == .waiting, !jamiya.everyoneJoined, let start = jamiya.startDate else { return }
        let fireDate = BenahTime.startOfDay(start).addingTimeInterval(9 * 3600)
        guard fireDate > .now, await NotificationPermission.isAllowed() else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(jamiya.name) is still waiting for members"
        content.body = "It starts today only if everyone joins. Tap to pick a later date."
        content.sound = .default
        content.userInfo = ["groupId": jamiya.id, "module": Module.jamiya.rawValue]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fireDate.timeIntervalSinceNow), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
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
