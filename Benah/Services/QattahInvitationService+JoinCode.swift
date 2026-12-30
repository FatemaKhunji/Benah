// QattahInvitationService+JoinCode.swift
// Join a Qattah with the code the host shared (e.g. Q-7K2Q9). See QattahJoining.swift for which
// ones have a code, and JoinWithCodeFlow for the screens.

import Foundation

extension QattahInvitationService {
    /// Q for Qattah, then the same 5 letters and numbers as the other modules.
    static func makeJoinCode() -> String { "Q" + JamiyaService.makeJoinCode().dropFirst() }

    /// The entry that says which Qattah a code opens. Saved together with the Qattah's own
    /// `joinCode` (the rules check that the two belong together).
    static func lookup(for code: String, qattahId: String, hostId: String) -> BatchWrite {
        let entry = JoinCode(id: JamiyaService.normalised(code), module: .qattah, groupId: qattahId, hostId: hostId)
        return BatchWrite(path: FirestorePath.joinCode(entry.id), value: entry)
    }

    /// The Qattah a code belongs to, or nil when it isn't a Qattah code.
    func find(code: String) async throws -> Qattah? {
        let wanted = JamiyaService.normalised(code)
        guard !wanted.isEmpty,
              let entry = try await store.get(JoinCode.self, at: FirestorePath.joinCode(wanted)),
              entry.module == .qattah else { return nil }
        return try await closedIfRefused { try await store.get(Qattah.self, at: path(entry.groupId)) }
    }

    /// Adds me straight away. If I was invited this accepts, and if I had left I'm back.
    func joinWithCode(_ qattahId: String) async throws {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        guard !me.isLimited else { throw AccountLimitError.restricted }
        try await GroupReview.ensureOpen(qattahId, store: store)
        try await PauseCheck.ensureAllowed(.qattah, .join, me: me, store: store)
        let myId = me.id
        let qattah = try await closedIfRefused {
            try await store.update(Qattah.self, at: path(qattahId)) { try $0.joinWithCode(myId) }
        }
        try? await session.notifications.send(
            to: [qattah.hostId], kind: .general, module: .qattah,
            title: "\(me.fullName) joined \(qattah.title)", body: "They used your join code.",
            groupId: qattah.id, from: myId)
    }

    /// Host: gives a code to a Qattah made before there were codes.
    func addJoinCode(to qattah: Qattah) async throws {
        guard qattah.joinCode == nil, qattah.supportsJoinCode, qattah.status == .open, !qattah.isFinished,
              qattah.hostId == session.userId else { return }
        let code = Self.makeJoinCode()
        try await store.writeTogether([
            BatchWrite(path: path(qattah.id), value: OnlyCode(joinCode: code), merge: true),
            Self.lookup(for: code, qattahId: qattah.id, hostId: qattah.hostId),
        ])
    }

    private struct OnlyCode: Encodable { let joinCode: String }

    /// Someone who isn't in it can only read a Qattah that is open to new people. The rules
    /// refusing it means that it has closed.
    private func closedIfRefused<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch let error as NSError where error.isPermissionDenied {
            throw Qattah.JoinError.closed
        }
    }
}
