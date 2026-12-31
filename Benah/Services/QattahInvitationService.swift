// QattahInvitationService.swift
// Answering an invitation to a collection, and leaving one. Works like Lammah's and Jam'iya's:
// the host is told either way, and a restricted account can only decline.
// Joining with a code is in QattahInvitationService+JoinCode.swift.

import Foundation

@MainActor
struct QattahInvitationService {
    let session: AppSession

    var store: DataStore { session.store }
    func path(_ id: String) -> String { "\(FirestorePath.qattahs)/\(id)" }

    func accept(_ qattahId: String) async throws {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        guard !me.isLimited else { throw AccountLimitError.restricted }
        try await GroupReview.ensureOpen(qattahId, store: store)
        try await PauseCheck.ensureAllowed(.qattah, .join, me: me, store: store)
        let myId = me.id
        let qattah = try await store.update(Qattah.self, at: path(qattahId)) { try $0.acceptInvitation(myId) }
        try? await session.notifications.send(
            to: [qattah.hostId], kind: .general, module: .qattah,
            title: "\(me.fullName) joined \(qattah.title)",
            body: "\(qattah.joinedIds.count) of \(qattah.currentIds.count) people have joined.",
            groupId: qattah.id, from: myId)
    }

    func decline(_ qattahId: String) async throws {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        let myId = me.id
        guard let before = try await store.get(Qattah.self, at: path(qattahId)), before.invitedIds.contains(myId) else {
            throw Qattah.InvitationError.notInvited
        }
        // Told first, while I'm still in it (the rules only allow notifications in a group).
        try? await session.notifications.send(
            to: [before.hostId], kind: .invitationDeclined, module: .qattah,
            title: "\(me.fullName) declined your invitation", body: before.title,
            groupId: before.id, from: myId)
        _ = try await store.update(Qattah.self, at: path(qattahId)) { try $0.declineInvitation(myId) }
    }

    /// I leave a collection. What I gave, and its payment records, stay.
    func leave(_ qattahId: String) async throws {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        let myId = me.id
        let qattah = try await store.update(Qattah.self, at: path(qattahId)) { try $0.leave(myId) }
        // Not waited for: the page closes straight away.
        Task { await tellHost(of: qattah, "\(me.fullName) left \(qattah.title)",
                       (qattah.paid[myId] ?? .zero) > .zero ? "What they gave stays in the collection." : "They hadn't given anything.") }
    }

    /// Undo of leaving: only my own membership changes, on the newest copy.
    func undoLeave(_ qattahId: String) async throws {
        guard let me = session.currentUser else { throw DataStoreError.notFound }
        let myId = me.id
        let qattah = try await store.update(Qattah.self, at: path(qattahId)) { try $0.comeBack(myId) }
        await tellHost(of: qattah, "\(me.fullName) is back in \(qattah.title)", "They undid leaving it.")
    }

    private func tellHost(of qattah: Qattah, _ title: String, _ body: String) async {
        try? await session.notifications.send(to: [qattah.hostId], kind: .general, module: .qattah,
                                              title: title, body: body, groupId: qattah.id, from: session.userId)
    }
}
