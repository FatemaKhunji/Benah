// QattahAutoClose.swift
// A Qattah closes by itself once everyone has paid, or once everyone who paid agreed.
//
// The host's app does it: whenever it sees one of the host's open Qattahs fully paid, it
// closes it and tells the others. (When people agree, the last yes already closes it; this
// is the second chance if that couldn't be saved.) Until then every screen already treats it as finished (`Qattah.isFinished`).

import Foundation

@MainActor
enum QattahAutoClose {
    /// Qattahs already tried in this app run, so one isn't closed twice.
    private static var tried: Set<String> = []

    static func check(_ qattahs: [Qattah], me uid: String, session: AppSession) {
        for qattah in qattahs where qattah.hostId == uid && qattah.status == .open
            && (qattah.isSettled || qattah.everyoneAgreedToClose) && !tried.contains(qattah.id) {
            tried.insert(qattah.id)
            Task { await close(qattah, me: uid, session: session) }
        }
    }

    private static func close(_ qattah: Qattah, me uid: String, session: AppSession) async {
        // Wait out the 8-second Undo after "Mark paid", so an undo isn't blocked by a
        // Qattah that closed in the meantime. The check below runs on the newest copy.
        if qattah.isSettled { try? await Task.sleep(for: .seconds(10)) }
        do {
            let saved = try await session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattah.id)") { latest in
                guard latest.status == .open, latest.isSettled || latest.everyoneAgreedToClose else { throw Skip() }
                latest.status = .closed
            }
            tried.remove(qattah.id) // an admin can open it again (a payment marked by mistake)
            let others = saved.currentIds.filter { $0 != uid }
            try? await session.notifications.send(
                to: others, kind: .general, module: .qattah,
                title: saved.isSettled ? "\(saved.title) is fully paid" : "\(saved.title) was closed",
                body: saved.isSettled ? "Everyone has paid, so it was closed." : "Everyone who paid agreed.",
                groupId: saved.id, from: uid)
        } catch {
            // Not settled any more (e.g. undone), or offline: allow another try later.
            tried.remove(qattah.id)
            if !(error is Skip) { print("⚠️ Qattah auto-close: \(error)") }
        }
    }

    private struct Skip: Error {}
}
