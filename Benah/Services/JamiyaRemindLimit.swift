// JamiyaRemindLimit.swift
// One "Remind" per member, per Jam'iya, every hour, whichever Remind button is used.
//
// 📘 Learning note
// The times are kept on this phone (UserDefaults), apart for each signed-in person.
// Invitation reminders have their own rule (ReminderCooldown), and the automatic
// reminders don't count here.

import Foundation
import Observation

/// Who was reminded, and when. Pure, so it can be tested.
struct JamiyaRemindTimes: Equatable, Sendable {
    /// The same wait as in a Qattah.
    static let gap = Qattah.reminderGap

    private(set) var times: [String: Date] = [:]

    init(_ times: [String: Date] = [:]) { self.times = times }

    private static func key(_ memberId: String, _ jamiyaId: String) -> String { "\(jamiyaId)/\(memberId)" }

    /// When this member may be reminded again; nil = now.
    func next(_ memberId: String, in jamiyaId: String, now: Date = .now) -> Date? {
        // A time that is still to come: the phone's clock was moved back. It doesn't count.
        guard let last = times[Self.key(memberId, jamiyaId)], last <= now else { return nil }
        let next = last.addingTimeInterval(Self.gap)
        return next > now ? next : nil
    }

    /// Marks those who may be reminded now, and returns them. Marked before anything is sent,
    /// so a second fast tap finds nobody left.
    mutating func claim(_ memberIds: [String], in jamiyaId: String, now: Date = .now) -> [String] {
        var allowed: [String] = []
        for id in memberIds where next(id, in: jamiyaId, now: now) == nil && !allowed.contains(id) {
            allowed.append(id)
        }
        for id in allowed { times[Self.key(id, jamiyaId)] = now }
        return allowed
    }

    /// It couldn't be sent: they may be reminded again right away.
    mutating func release(_ memberId: String, in jamiyaId: String) { times[Self.key(memberId, jamiyaId)] = nil }

    /// Without the ones whose hour is over.
    func current(now: Date = .now) -> JamiyaRemindTimes {
        JamiyaRemindTimes(times.filter { $0.value <= now && $0.value.addingTimeInterval(Self.gap) > now })
    }
}

/// The saved times. Screens that show them redraw when a reminder is sent and when an hour ends.
@Observable
@MainActor
final class JamiyaRemindLimit {
    static let shared = JamiyaRemindLimit()

    private var people: [String: JamiyaRemindTimes] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var wake: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private static func key(_ uid: String) -> String { "jamiyaReminded.\(uid)" }

    private func times(of uid: String) -> JamiyaRemindTimes {
        if let known = people[uid] { return known }
        let saved = JamiyaRemindTimes(defaults.dictionary(forKey: Self.key(uid)) as? [String: Date] ?? [:]).current()
        if wake == nil { wakeUp(for: saved, of: uid) }
        return saved
    }

    private func save(_ times: JamiyaRemindTimes, of uid: String) {
        let times = times.current()
        people[uid] = times
        defaults.set(times.times, forKey: Self.key(uid))
        wakeUp(for: times, of: uid)
    }

    /// When the first hour ends, the screens redraw and the button works again.
    private func wakeUp(for times: JamiyaRemindTimes, of uid: String) {
        wake?.cancel()
        wake = nil
        guard let first = times.times.values.min() else { return }
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, first.addingTimeInterval(JamiyaRemindTimes.gap).timeIntervalSinceNow + 0.5)))
            guard !Task.isCancelled, let self else { return }
            self.save(self.times(of: uid), of: uid)
        }
    }

    /// When `uid` may remind this member again; nil = now.
    func next(_ memberId: String, in jamiyaId: String, by uid: String?) -> Date? {
        guard let uid else { return nil }
        return times(of: uid).next(memberId, in: jamiyaId)
    }

    func claim(_ memberIds: [String], in jamiyaId: String, by uid: String) -> [String] {
        var times = times(of: uid)
        let allowed = times.claim(memberIds, in: jamiyaId)
        if !allowed.isEmpty { save(times, of: uid) }
        return allowed
    }

    func release(_ memberId: String, in jamiyaId: String, by uid: String) {
        var times = times(of: uid)
        times.release(memberId, in: jamiyaId)
        save(times, of: uid)
    }

    /// The same words as a Qattah's.
    static func note(_ next: Date) -> String {
        "Reminder sent. You can remind again at \(next.formatted(date: .omitted, time: .shortened))."
    }
}
