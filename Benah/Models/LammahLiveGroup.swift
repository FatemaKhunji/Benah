// LammahLiveGroup.swift
//
// A "Live group": everyone in one of my Lammahs, offered as a ready-made group when picking
// people (e.g. to create a Qattah for what I paid). Nothing extra is saved: it is read from
// the Lammah itself, so it follows who is in it and disappears by itself.
//
// Every member gets it, once the Lammah has a date, until 3 days after that day. Any of them
// can save it as a permanent list of their own (Home, "Your Lists").

import Foundation

struct LammahLiveGroup: Identifiable, Hashable, Sendable {
    /// The Lammah's id.
    let id: String
    let name: String
    /// Everyone in the Lammah except me (people still only invited are not in it).
    let personIds: [String]

    static func groups(from lammahs: [Lammah], userId: String, now: Date = .now) -> [LammahLiveGroup] {
        lammahs
            .filter { lammah in
                guard lammah.memberIds.contains(userId), let ends = lammah.liveGroupEnds else { return false }
                return now < ends
            }
            .sorted { ($0.confirmedDate ?? now) < ($1.confirmedDate ?? now) }
            .compactMap { lammah in
                let people = lammah.memberIds.filter { $0 != userId }
                return people.isEmpty ? nil : LammahLiveGroup(id: lammah.id, name: lammah.title, personIds: people)
            }
    }

    /// My Live groups right now. Empty if they can't be read.
    static func load(for userId: String, from store: any DataStore) async -> [LammahLiveGroup] {
        let lammahs = (try? await store.list(Lammah.self, in: FirestorePath.lammahs,
                                             whereArray: "participantIds", contains: userId)) ?? []
        return groups(from: lammahs, userId: userId)
    }
}

extension Lammah {
    /// When its Live group goes away: after 3 full days following the Lammah's day.
    var liveGroupEnds: Date? {
        confirmedDate.flatMap {
            BenahTime.calendar.date(byAdding: .day, value: 4, to: BenahTime.startOfDay($0))
        }
    }
}
