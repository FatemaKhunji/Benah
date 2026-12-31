// JamiyaRemindLimit.swift
// One "Remind" per member, per Jam'iya, every hour, whoever sends it and whichever button is used.
//
// 📘 Learning note
// The time of each member's last reminder is saved in Firestore (PaymentReminder), so the host and
// the receiver see each other's, and the rules refuse a second one within the hour. The times are
// also kept on this phone (UserDefaults), apart for each signed-in person: against fast second
// taps, and as the only limit while the rules on the server don't know the shared times yet.
// Invitation reminders have their own rule (ReminderCooldown), and the automatic
// reminders don't count here.

import SwiftUI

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
    /// Jam'iya → member → the shared time. Only the Jam'iyas whose shared times the server allows.
    private var stamps: [String: [String: Date]] = [:]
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
        let now = Date.now
        let ends = (Array(times.times.values) + stamps.values.flatMap(\.values))
            .map { $0.addingTimeInterval(JamiyaRemindTimes.gap) }.filter { $0 > now }
        guard let first = ends.min() else { return }
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, first.timeIntervalSinceNow + 0.5)))
            guard !Task.isCancelled, let self else { return }
            self.stamps = self.stamps // the time is over: whoever shows it redraws
            self.save(self.times(of: uid), of: uid)
        }
    }

    /// When `uid` may remind this member again; nil = now.
    func next(_ memberId: String, in jamiyaId: String, by uid: String?) -> Date? {
        guard let uid else { return nil }
        return [times(of: uid).next(memberId, in: jamiyaId), sharedNext(memberId, in: jamiyaId)].compactMap(\.self).max()
    }

    // MARK: Shared times

    /// The server knows the shared times, so the receiver can remind too.
    func isShared(_ jamiyaId: String) -> Bool { stamps[jamiyaId] != nil }

    private func sharedNext(_ memberId: String, in jamiyaId: String, now: Date = .now) -> Date? {
        guard let last = stamps[jamiyaId]?[memberId] else { return nil }
        // The server's clock. If this phone's is behind, it's never more than an hour from now.
        let next = min(last, now).addingTimeInterval(JamiyaRemindTimes.gap)
        return next > now ? next : nil
    }

    /// All the shared times of a Jam'iya, as the server has them. Nil: not allowed (yet).
    func setShared(_ reminders: [PaymentReminder]?, in jamiyaId: String, for uid: String) {
        let times = reminders.map { Dictionary($0.map { ($0.id, $0.lastSentAt) }, uniquingKeysWith: max) }
        guard stamps[jamiyaId] != times else { return }
        stamps[jamiyaId] = times
        wakeUp(for: self.times(of: uid), of: uid)
    }

    /// One shared time, just read or written.
    func note(_ reminder: PaymentReminder?, of memberId: String, in jamiyaId: String, for uid: String) {
        stamps[jamiyaId, default: [:]][memberId] = reminder?.lastSentAt
        wakeUp(for: times(of: uid), of: uid)
    }

    /// Follows the shared times while a page shows Remind. While the server refuses, asks again
    /// now and then: once its rules know them, the page switches by itself.
    func follow(_ jamiyaId: String, store: DataStore, for uid: String) async {
        while !Task.isCancelled {
            do {
                for try await reminders in store.listen(PaymentReminder.self, in: FirestorePath.paymentReminders(of: jamiyaId)) {
                    setShared(reminders, in: jamiyaId, for: uid)
                }
                return
            } catch let error as NSError where error.isPermissionDenied {
                setShared(nil, in: jamiyaId, for: uid)
            } catch {} // no connection: keeps what it has
            try? await Task.sleep(for: Self.askAgain)
        }
    }

    /// Changed only by the tests.
    static var askAgain = Duration.seconds(60)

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

    /// What to say when nobody was reminded. Nil when it was sent.
    static func problem(_ result: JamiyaService.RemindResult) -> String? {
        guard result.reminded.isEmpty else { return nil }
        return result.tooSoon ? "They were already reminded less than an hour ago. Try again later."
            : "Couldn't send the reminder. Check your connection and try again."
    }

    /// The same words as a Qattah's.
    static func note(_ next: Date) -> String {
        "Reminder sent. You can remind again at \(next.formatted(date: .omitted, time: .shortened))."
    }
}

extension NSError {
    /// The Firestore rules refused it.
    var isPermissionDenied: Bool { domain == "FIRFirestoreErrorDomain" && code == 7 }
}

/// Keeps the shared reminder times current while this page or sheet is open.
private struct FollowsReminders: ViewModifier {
    let jamiyaId: String
    let isOn: Bool
    @Environment(AppSession.self) private var session

    func body(content: Content) -> some View {
        content.task(id: "\(jamiyaId)-\(isOn)") {
            guard isOn, let me = session.currentUser?.id else { return }
            await JamiyaRemindLimit.shared.follow(jamiyaId, store: session.store, for: me)
        }
    }
}

extension View {
    /// For a page or sheet with a Remind button. `isOn`: this person has that button.
    func followsReminders(of jamiyaId: String, isOn: Bool) -> some View {
        modifier(FollowsReminders(jamiyaId: jamiyaId, isOn: isOn))
    }
}
