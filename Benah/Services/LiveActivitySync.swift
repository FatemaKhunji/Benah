// LiveActivitySync.swift
// Starts, updates and ends today's Live Activity (Dynamic Island + Lock Screen).
//
// 📘 Learning note: what a Live Activity can do without a server
// The app can only START one while it's open, so it appears the first time Benah is opened
// on the day. The countdown then runs by itself. Without push messages (they need a paid
// Apple developer team) the count and the ending only change while the app is running.
// iOS also ends every Live Activity after about 8 hours; opening Benah starts it again.

import ActivityKit
import Foundation

/// Picks what today's Live Activity shows. Pure data, so it's easy to test.
enum LiveActivityPicker {
    struct Pick: Equatable {
        var attributes: BenahActivityAttributes
        var state: BenahActivityAttributes.ContentState
    }

    /// The soonest deadline today (Bahrain), or nil when there's nothing. An outing that has
    /// already started comes after anything still ahead, such as a payment.
    static func pick(jamiyas: [Jamiya], lammahs: [Lammah], me uid: String, now: Date = .now) -> Pick? {
        let picks = jamiyas.compactMap { payment($0, me: uid, now: now) }
            + lammahs.compactMap { outing($0, me: uid, now: now) }
        func order(_ pick: Pick) -> (Int, Date, String) {
            (pick.attributes.isUnderway(at: now) ? 1 : 0, pick.attributes.target(at: now), pick.attributes.groupId)
        }
        return picks.min { order($0) < order($1) }
    }

    /// My payment is due today and I haven't paid.
    private static func payment(_ jamiya: Jamiya, me uid: String, now: Date) -> Pick? {
        guard jamiya.listGroup(for: uid) == .active, !jamiya.hasPaid(uid),
              jamiya.noticeDue(now: now) == .dueToday else { return nil }
        let paid = jamiya.memberIds.filter(jamiya.hasPaid).count
        return Pick(
            attributes: .init(kind: .payment, groupId: jamiya.id, groupName: jamiya.name,
                              deadline: jamiya.dueDate(ofRound: jamiya.currentRound)),
            state: .init(countLabel: "\(paid) of \(jamiya.memberCount) paid",
                         progress: Double(paid) / Double(max(jamiya.memberCount, 1))))
    }

    /// A confirmed outing today that isn't over and that I haven't said no to. An all-day one
    /// starts at 8 am, so it's usually already under way: then it counts down to the end.
    private static func outing(_ lammah: Lammah, me uid: String, now: Date) -> Pick? {
        guard lammah.stage == .confirmed, lammah.memberIds.contains(uid), lammah.attendance?[uid] != false,
              let date = lammah.confirmedDate, BenahTime.days(from: now, to: date) == 0 else { return nil }
        let day = BenahTime.startOfDay(date)
        func hour(_ hour: Int) -> Date { day.addingTimeInterval(Double(hour) * 3600) }
        let parts = lammah.confirmedParts.flatMap { $0.isTimeSet ? $0 : nil }
        let start = parts?.min().map { hour($0.startHour) } ?? date
        let end = parts?.max().map { hour($0.endHour) }
        let hasTime = start > day
        // No time chosen: it stays until the end of the day.
        let deadline = hasTime ? start : day.addingTimeInterval(86_399)
        guard (end ?? deadline) > now else { return nil }
        let going = lammah.attendingIds.count
        return Pick(
            attributes: .init(kind: .outing, groupId: lammah.id, groupName: lammah.title,
                              deadline: deadline, end: end, hasTime: hasTime),
            state: .init(countLabel: going > 0 ? "\(going) going" : nil))
    }
}

@MainActor
enum LiveActivitySync {
    private typealias BenahActivity = Activity<BenahActivityAttributes>

    /// Shows the right activity for the latest data. `lammahs` is nil until they've loaded.
    static func sync(jamiyas: [Jamiya], lammahs: [Lammah]?, me uid: String, now: Date = .now) {
        let running = running
        // Don't end an outing only because the Lammahs haven't loaded yet.
        if lammahs == nil, running.contains(where: { $0.attributes.kind == .outing }) { return }

        guard let pick = LiveActivityPicker.pick(jamiyas: jamiyas, lammahs: lammahs ?? [], me: uid, now: now) else {
            end(running)
            return
        }
        let content = ActivityContent(state: pick.state, staleDate: pick.attributes.target(at: now))
        if let current = running.first(where: { $0.attributes == pick.attributes }) {
            end(running.filter { $0.id != current.id })
            // The stale date moves from the outing's start to its end once it has started.
            if current.content.state != pick.state || current.content.staleDate != content.staleDate {
                Task { await current.update(content) }
            }
            return
        }
        end(running)
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              !wasSwipedAway(pick.attributes, now: now) else { return }
        // Fails when the app isn't on screen; the next time it opens tries again.
        do {
            _ = try BenahActivity.request(attributes: pick.attributes, content: content)
            remember(pick.attributes, now: now)
        } catch {
            print("⚠️ Live Activity didn't start: \(error)")
        }
    }

    /// Signed out: nothing about this account stays on the Lock Screen.
    static func endAll() {
        end(BenahActivity.activities)
    }

    private static var running: [BenahActivity] {
        BenahActivity.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
    }

    private static func end(_ activities: [BenahActivity]) {
        guard !activities.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: startedKey)
        Task {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    // MARK: Swiped away

    // If the person swiped it off the Lock Screen, don't bring it back every time they open
    // Benah. We started it, didn't end it, and it's gone before iOS's 8 hours: they removed it.
    private static let startedKey = "liveActivityStarted"
    private static let systemLimit: TimeInterval = 8 * 3600

    private static func identity(_ attributes: BenahActivityAttributes) -> String {
        "\(attributes.kind.rawValue)-\(attributes.groupId)-\(Int(attributes.deadline.timeIntervalSince1970))"
    }

    private static func remember(_ attributes: BenahActivityAttributes, now: Date) {
        UserDefaults.standard.set(["id": identity(attributes), "at": now], forKey: startedKey)
    }

    private static func wasSwipedAway(_ attributes: BenahActivityAttributes, now: Date) -> Bool {
        guard let started = UserDefaults.standard.dictionary(forKey: startedKey),
              started["id"] as? String == identity(attributes),
              let at = started["at"] as? Date else { return false }
        return now.timeIntervalSince(at) < systemLimit
    }
}
