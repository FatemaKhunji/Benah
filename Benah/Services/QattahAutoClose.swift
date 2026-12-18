// QattahAutoClose.swift
// A Qattah closes by itself once everyone has paid.
//
// Only the host may change the status (the rules check it), so the host's app does it:
// whenever it sees one of the host's open Qattahs fully paid, it closes it and tells the
// others. Until then every screen already treats it as finished (`Qattah.isFinished`).

import Foundation

@MainActor
enum QattahAutoClose {
    /// Qattahs already tried in this app run, so one isn't closed twice.
    private static var tried: Set<String> = []

    static func check(_ qattahs: [Qattah], me uid: String, session: AppSession) {
        for qattah in qattahs where qattah.hostId == uid && qattah.status == .open
            && qattah.isSettled && !tried.contains(qattah.id) {
            tried.insert(qattah.id)
            Task { await close(qattah, me: uid, session: session) }
        }
    }

    private static func close(_ qattah: Qattah, me uid: String, session: AppSession) async {
        do {
            let saved = try await session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattah.id)") { latest in
                guard latest.status == .open, latest.isSettled else { throw Skip() }
                latest.status = .closed
            }
            let others = saved.participantIds.filter { $0 != uid }
            try? await session.notifications.send(
                to: others, kind: .general, module: .qattah,
                title: "\(saved.title) is fully paid",
                body: "Everyone has paid, so it was closed.",
                groupId: saved.id, from: uid)
        } catch {
            // Not settled any more, or offline: try again next time the app starts.
            if !(error is Skip) { print("⚠️ Qattah auto-close: \(error)") }
        }
    }

    private struct Skip: Error {}
}
