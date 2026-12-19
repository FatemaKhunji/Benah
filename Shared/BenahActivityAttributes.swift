// BenahActivityAttributes.swift
// What today's Live Activity (Dynamic Island + Lock Screen card) knows. In BOTH targets:
// the app starts it (Benah/Services/LiveActivitySync.swift), the widget extension draws it
// (BenahWidget/BenahLiveActivity.swift).
//
// Never put an amount of money in here: it shows on the Lock Screen.

import ActivityKit
import Foundation

struct BenahActivityAttributes: ActivityAttributes, Equatable {
    enum Kind: String, Codable, Sendable {
        /// Jam'iya: my payment is due by the end of today.
        case payment
        /// Lammah: the outing is today.
        case outing
    }

    /// The part that can change while it's showing.
    struct ContentState: Codable, Hashable, Sendable {
        /// "3 of 5 paid" / "5 going". nil = nothing to count yet.
        var countLabel: String?
        /// 0...1 for the Jam'iya bar.
        var progress: Double?
    }

    var kind: Kind
    var groupId: String
    var groupName: String
    /// What it counts down to: the end of the payment day, or the outing's start.
    var deadline: Date
    /// When the outing ends. Once it has started, the countdown goes on to this.
    var end: Date? = nil
    /// False for an outing with no time chosen: it says "Today" instead of counting down.
    var hasTime = true

    /// An outing that has started and isn't over.
    func isUnderway(at now: Date) -> Bool {
        guard let end else { return false }
        return deadline <= now && now < end
    }

    /// What the countdown runs to at `now`.
    func target(at now: Date) -> Date { isUnderway(at: now) ? (end ?? deadline) : deadline }

    var module: UpNextModule { kind == .payment ? .jamiya : .lammah }
}
