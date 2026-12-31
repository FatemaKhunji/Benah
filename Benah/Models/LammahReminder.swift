// LammahReminder.swift
// What a tapped Lammah notification should do: open the page it asked for, or say why
// there is nothing left to do. No screens and no saving here, so it is easy to test.

import Foundation

/// What a reminder asked for. Saved in the notification's `referenceId`.
enum LammahReminderTopic: String, Sendable {
    case availability, dateVote, venueVote, attendance, revote

    /// The topic of a reminder. Reminders sent before the topic was saved are recognised
    /// by their text. Nil for any other kind of notification.
    init?(_ notification: AppNotification) {
        guard notification.module == .lammah, notification.kind == .reminder else { return nil }
        if let saved = notification.referenceId.flatMap(LammahReminderTopic.init(rawValue:)) {
            self = saved
        } else if notification.body.hasPrefix("Vote on a date") {
            self = .dateVote
        } else if notification.body.hasPrefix("Vote on a place") {
            self = .venueVote
        } else {
            self = .availability
        }
    }
}

extension Lammah {
    /// What the host can remind people of at this step. Nil when it waits for nobody's answer.
    var reminderTopic: LammahReminderTopic? {
        guard !isOver else { return nil }
        switch stage {
        case .collectingAvailability: return .availability
        case .dateVote: return pendingRevoteIds.isEmpty ? .dateVote : .revote
        case .venueVote:
            guard isVenueVoteOpen else { return nil }
            return pendingRevoteIds.isEmpty ? .venueVote : .revote
        case .confirmed: return isFinalised ? nil : .attendance
        case .completed: return nil
        }
    }

    /// Who hasn't answered yet: only people who joined, and never the host.
    var remindableIds: [String] {
        guard reminderTopic != nil else { return [] }
        let waiting = switch stage {
        case .collectingAvailability: waitingForAvailability
        case .dateVote: waitingForDateVote
        case .venueVote: waitingForVenueVote
        case .confirmed: waitingForAttendance
        case .completed: [String]()
        }
        return waiting.filter { $0 != hostId }
    }

    /// The hour between two reminders is counted for each step: a new vote can be reminded at once.
    var reminderKey: String? { reminderTopic.map { "\(id)-\(stage.rawValue)-\($0.rawValue)" } }
}

enum LammahNotificationResult: Equatable, Sendable {
    /// Open the Lammah: it shows the page for its current step.
    case open
    /// I already did what the reminder asked for.
    case alreadyDone(LammahReminderTopic)
    /// The Lammah moved on before I did it.
    case closed
    case deleted
    /// The Lammah still exists but I'm not in it any more.
    case notMember

    /// `lammah` is my copy of it; `topic` is nil for notifications that aren't reminders.
    static func of(_ lammah: Lammah, topic: LammahReminderTopic?, me: String) -> LammahNotificationResult {
        guard let topic else { return .open }
        let none = lammah.unavailable.contains(me)
        switch topic {
        case .availability:
            // Asked again after more days were added counts as not done (hasSharedAvailability).
            if lammah.hasSharedAvailability(me) || none { return .alreadyDone(topic) }
            return lammah.stage == .collectingAvailability ? .open : .closed
        case .dateVote:
            if lammah.hasVotedOnDate(me) { return .alreadyDone(topic) }
            return lammah.stage == .dateVote && !lammah.isDateVoteClosed && !none ? .open : .closed
        case .venueVote:
            if lammah.hasVotedOnVenue(me) || lammah.skipped.contains(me) { return .alreadyDone(topic) }
            return lammah.stage == .venueVote && lammah.isVenueVoteOpen ? .open : .closed
        case .revote:
            if lammah.needsRevote(me) { return .open }
            let chosenAgain = lammah.stage == .dateVote
                ? lammah.dateVotes[me].map { (lammah.revoteDays ?? []).contains($0) } ?? false
                : lammah.venueVotes[me].map { (lammah.revoteVenueIds ?? []).contains($0) } ?? false
            return chosenAgain ? .alreadyDone(topic) : .closed
        case .attendance:
            if lammah.attendance?[me] != nil { return .alreadyDone(topic) }
            return lammah.stage == .confirmed && !lammah.isFinalised && !lammah.isOver ? .open : .closed
        }
    }

    /// The pop-up's title and message. Nil when the Lammah just opens.
    func message(title: String?) -> (title: String, message: String)? {
        let name = title ?? "this Lammah"
        switch self {
        case .open:
            return nil
        case .alreadyDone(.availability):
            return ("You've already done this", "You've already answered which days you're free for \(name).")
        case .alreadyDone(.dateVote):
            return ("You've already done this", "You've already voted on a date for \(name).")
        case .alreadyDone(.venueVote):
            return ("You've already done this", "You've already voted on a place for \(name).")
        case .alreadyDone(.revote):
            return ("You've already done this", "You've already chosen again in \(name).")
        case .alreadyDone(.attendance):
            return ("You've already done this", "You've already answered about children for \(name).")
        case .closed:
            return ("This step has closed", "\(name) has moved on, so there's nothing to answer any more.")
        case .deleted:
            return ("This Lammah was deleted", "There's nothing left to do.")
        case .notMember:
            return ("You're no longer in this Lammah", "There's nothing left to do.")
        }
    }

    /// The Lammah can still be looked at from the pop-up.
    var canView: Bool {
        switch self {
        case .open, .alreadyDone, .closed: true
        case .deleted, .notMember: false
        }
    }
}
