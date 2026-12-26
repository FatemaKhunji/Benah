// LammahLiveGroup.swift
//
// A "Live group": everyone in one of my Lammahs, offered as a ready-made group when picking
// people (e.g. to create a Qattah for what I paid). Nothing extra is saved: it is read from
// the Lammah itself, so it follows who is in it and disappears by itself.
//
// Only the host gets one, once the Lammah has a date, until 24 hours after that day ends.

import Foundation

struct LammahLiveGroup: Identifiable, Hashable, Sendable {
    /// The Lammah's id.
    let id: String
    let name: String
    /// Everyone in the Lammah except me (people still only invited are not in it).
    let personIds: [String]

    static func groups(from lammahs: [Lammah], hostId: String, now: Date = .now) -> [LammahLiveGroup] {
        lammahs
            .filter { lammah in
                guard lammah.hostId == hostId, let ends = lammah.liveGroupEnds else { return false }
                return now < ends
            }
            .sorted { ($0.confirmedDate ?? now) < ($1.confirmedDate ?? now) }
            .compactMap { lammah in
                let people = lammah.memberIds.filter { $0 != hostId }
                return people.isEmpty ? nil : LammahLiveGroup(id: lammah.id, name: lammah.title, personIds: people)
            }
    }

    /// My Live groups right now. Empty if they can't be read.
    static func load(for userId: String, from store: any DataStore) async -> [LammahLiveGroup] {
        let lammahs = (try? await store.list(Lammah.self, in: FirestorePath.lammahs,
                                             whereArray: "participantIds", contains: userId)) ?? []
        return groups(from: lammahs, hostId: userId)
    }
}

extension Lammah {
    /// When its Live group goes away: 24 hours after the end of the Lammah's day.
    var liveGroupEnds: Date? {
        confirmedDate.flatMap {
            BenahTime.calendar.date(byAdding: .day, value: 2, to: BenahTime.startOfDay($0))
        }
    }
}
