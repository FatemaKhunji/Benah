// AdminModels.swift
// Tasks X3 (Sarah Aljannusani): what the administrator screens work with.
//
//   adminLog/{id}  → AdminAction: one line per admin action (who, what, to whom, why).
//                    Written by the app at the moment of the action; nobody can edit or
//                    delete it afterwards (see firebase/firestore.rules). Read in Manage.
//
// AdminGroup is not saved anywhere: it's one row of the Groups list, made from a Jam'iya,
// a Lammah or a Qattah, so the admin screens can show all three the same way.

import Foundation

struct AdminAction: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case restrict, unrestrict, removeMember, closeGroup, deleteGroup
    }
    enum Target: String, Codable, Sendable { case user, jamiya, lammah, qattah }

    var id: String
    var kind: Kind
    var adminId: String
    var adminName: String
    var target: Target
    var targetId: String
    var targetName: String
    /// The member it was about, for group actions (e.g. who was removed).
    var personId: String? = nil
    var personName: String? = nil
    var note: String? = nil
    var createdAt: Date = .now
}

extension AdminAction.Target {
    init(_ module: Module) {
        switch module {
        case .jamiya: self = .jamiya
        case .lammah: self = .lammah
        case .qattah: self = .qattah
        }
    }
}

/// How long "Restrict account" lasts.
enum RestrictionLength: String, CaseIterable, Identifiable, Sendable {
    case week, month, untilLifted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: "7 days"
        case .month: "30 days"
        case .untilLifted: "Until lifted"
        }
    }

    /// When it ends by itself, or nil for "until an admin lifts it".
    func end(from start: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .week: calendar.date(byAdding: .day, value: 7, to: start)
        case .month: calendar.date(byAdding: .day, value: 30, to: start)
        case .untilLifted: nil
        }
    }
}

/// Where a group is in its life, the same three steps for every feature.
enum GroupPhase: String, CaseIterable, Identifiable, Sendable {
    case waiting, active, finished
    var id: String { rawValue }

    /// The chip / badge text, in each feature's own words.
    func title(for module: Module) -> String {
        switch (module, self) {
        case (.jamiya, .waiting): "Waiting"
        case (.jamiya, .active): "Running"
        case (.lammah, .waiting): "Planning"
        case (.lammah, .active): "Confirmed"
        case (.qattah, .waiting): "Waiting"
        case (.qattah, .active): "Collecting"
        case (.qattah, .finished): "Closed"
        case (_, .finished): "Finished"
        }
    }

    /// Which phases a feature actually has (a Qattah collects from the start).
    static func phases(for module: Module) -> [GroupPhase] {
        module == .qattah ? [.active, .finished] : [.active, .waiting, .finished]
    }
}

/// One group in the admin Groups list, whatever feature it belongs to.
struct AdminGroup: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case jamiya(Jamiya), lammah(Lammah), qattah(Qattah)
    }

    let source: Source

    var id: String {
        switch source {
        case .jamiya(let j): j.id
        case .lammah(let l): l.id
        case .qattah(let q): q.id
        }
    }

    var module: Module {
        switch source {
        case .jamiya: .jamiya
        case .lammah: .lammah
        case .qattah: .qattah
        }
    }

    var name: String {
        switch source {
        case .jamiya(let j): j.name
        case .lammah(let l): l.title
        case .qattah(let q): q.title
        }
    }

    var hostId: String {
        switch source {
        case .jamiya(let j): j.hostId
        case .lammah(let l): l.hostId
        case .qattah(let q): q.hostId
        }
    }

    /// Everyone in it, host included (invited people too, they're on the list).
    var memberIds: [String] {
        switch source {
        case .jamiya(let j): j.memberIds
        case .lammah(let l): l.participantIds
        case .qattah(let q): q.participantIds
        }
    }

    var createdAt: Date {
        switch source {
        case .jamiya(let j): j.createdAt
        case .lammah(let l): l.createdAt
        case .qattah(let q): q.createdAt
        }
    }

    var phase: GroupPhase {
        switch source {
        case .jamiya(let j):
            switch j.status {
            case .waiting: .waiting
            case .active: .active
            case .completed: .finished
            }
        case .lammah(let l):
            switch l.stage {
            case .collectingAvailability, .dateVote, .venueVote: .waiting
            case .confirmed: .active
            case .completed: .finished
            }
        case .qattah(let q):
            q.status == .closed ? .finished : .active
        }
    }

    var isFinished: Bool { phase == .finished }

    /// The second line of a row: money and progress, in a few words.
    var summary: String {
        switch source {
        case .jamiya(let j):
            switch j.status {
            case .waiting:
                let missing = max(j.memberCount - j.memberIds.count, 0)
                return missing == 0
                    ? "\(j.monthlyContribution.formatted()) a month · full"
                    : "\(j.monthlyContribution.formatted()) a month · waiting for \(missing) more"
            case .active:
                return "\(j.monthlyContribution.formatted()) a month · Round \(j.currentRound) of \(j.memberCount)"
            case .completed:
                return "\(j.monthlyContribution.formatted()) a month · finished"
            }
        case .lammah(let l):
            if let date = l.confirmedDate {
                return "On \(date.formatted(.dateTime.day().month(.abbreviated)))"
            }
            return "Still planning"
        case .qattah(let q):
            if let target = q.target, q.kind == .target {
                return "\(q.collected.formatted()) of \(target.formatted()) collected"
            }
            return "\(q.collected.formatted()) of \(q.total.formatted()) paid"
        }
    }

    /// The members an admin may remove: everyone but the host.
    var removableIds: [String] { memberIds.filter { $0 != hostId } }

    /// A Jam'iya that has started can't lose a member (everyone's turn and payout depend on
    /// the full circle). Before the start the place simply opens again: "2 of 3 joined".
    /// Delete is only for fake or test groups: once money has moved (a Jam'iya started, or
    /// someone besides the host paid into a Qattah) the group stays, so everyone keeps the
    /// history. Close it instead.
    var canDelete: Bool {
        switch source {
        case .jamiya(let j): j.status == .waiting
        case .lammah: true
        case .qattah(let q): q.paid.filter { $0.key != q.hostId && $0.value > .zero }.isEmpty
        }
    }

    /// A running Jam'iya isn't closed either: someone may already have taken the pot while
    /// others haven't yet. It finishes by itself after the last turn (an admin will be able to
    /// freeze it in Manage). Lammahs and Qattahs can be closed any time before they finish.
    var canClose: Bool {
        if case .jamiya(let j) = source { return j.status == .waiting }
        return !isFinished
    }

    var canRemoveMembers: Bool {
        if case .jamiya(let j) = source { return j.status == .waiting }
        return !isFinished
    }
}
