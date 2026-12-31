// LammahAutoClose.swift
// A Lammah closes by itself once only one person is left in it (nobody joined or invited besides them).
//
// The host's app does it, like QattahAutoClose: the security rules let only the host close a
// Lammah, and the last person left is always the host (a host who leaves hands it over first).

import Foundation

@MainActor
enum LammahAutoClose {
    static func check(_ lammahs: [Lammah], me uid: String, store: DataStore) {
        for lammah in lammahs where lammah.shouldCloseAlone(for: uid) {
            Task { await close(lammah.id, me: uid, store: store) }
        }
    }

    /// Checked again on the newest copy: someone may have joined with the code meanwhile.
    /// Offline or refused: tried again the next time the list changes or opens.
    static func close(_ lammahId: String, me uid: String, store: DataStore) async {
        _ = try? await store.update(Lammah.self, at: "\(FirestorePath.lammahs)/\(lammahId)") { latest in
            guard latest.shouldCloseAlone(for: uid) else { throw LammahError.wrongStage }
            latest.stage = .completed
        }
    }
}
