// LammahService+JoinCode.swift
// Join a Lammah with the code the host shared (e.g. L-7K2Q9). Like Jam'iya:
// knowing the code is the host's approval, so you're in straight away.

import Foundation

extension LammahService {
    /// The Lammah a code belongs to, or nil when the code isn't a Lammah code.
    func find(code: String) async throws -> Lammah? {
        let wanted = JamiyaService.normalised(code)
        guard !wanted.isEmpty,
              let lookup = try await store.get(JoinCode.self, at: FirestorePath.joinCode(wanted)),
              lookup.module == .lammah else { return nil }
        return try await store.get(Lammah.self, at: path(lookup.groupId))
    }

    /// Adds me to the Lammah. If I was already invited, this accepts the invitation.
    func joinWithCode(_ lammahId: String) async throws {
        let myId = me.id
        guard !me.isLimited else { throw LammahError.invalid("Your account can't join groups right now") }
        try await GroupReview.ensureOpen(lammahId, store: store)
        try await PauseCheck.ensureAllowed(.lammah, .join, me: me, store: store)
        let lammah = try await change(lammahId) { lammah in
            guard lammah.stage != .completed else { throw LammahError.closed }
            // Everyone else left: it's closing (see LammahAutoClose).
            guard lammah.participantIds.count > 1 else { throw LammahError.closed }
            if lammah.invitedIds.contains(myId) {
                lammah.invitedIds.removeAll { $0 == myId }
                return
            }
            guard !lammah.participantIds.contains(myId) else { throw LammahError.invalid("You're already in this Lammah") }
            guard lammah.participantIds.count <= LammahRules.maxInvites else { throw LammahError.invalid("This Lammah is full") }
            lammah.participantIds.append(myId)
        }
        await notify([lammah.hostId], kind: .general, title: "\(me.fullName) joined \(lammah.title)",
                     body: "They used your join code.", lammah: lammah)
        await settleAfterJoining(lammahId)
    }
}
