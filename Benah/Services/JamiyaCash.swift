// JamiyaCash.swift
// "Paid cash" with Undo. Nothing is sent while Undo is offered: the row only looks paid on this phone.
// Then it's saved and the member is told. The receiver can't take a saved payment back (see firestore.rules),
// so Undo simply never sends it. After that they can report it, and an admin can change it.

import SwiftUI
import UIKit

@MainActor
@Observable
final class JamiyaCash {
    static let shared = JamiyaCash()

    struct Item: Identifiable {
        let id: String
        let jamiyaId: String
        let share: JamiyaShare
        let receiverId: String
        let markedAt = Date.now
    }

    /// Marked, and not in the live copy of the Jam'iya yet.
    private(set) var items: [Item] = []
    /// The one that can still be undone.
    @ObservationIgnored private var waiting: (id: String, timer: Task<Void, Never>, save: @MainActor () async -> Void)?

    private init() {
        // Leaving the app can end it: save now, don't wait for the timer.
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { JamiyaCash.shared.saveNow() }
        }
    }

    /// Shows it as paid, and saves it when the time for Undo is over. `save` returns false if it failed.
    func mark(_ share: JamiyaShare, in jamiyaId: String, by receiverId: String, save: @escaping @MainActor () async -> Bool) -> String {
        saveNow() // the one before: its Undo is gone
        let item = Item(id: JamiyaPayment.unsavedPrefix + UUID().uuidString, jamiyaId: jamiyaId, share: share, receiverId: receiverId)
        items.append(item)
        let work: @MainActor () async -> Void = {
            // Saved: a moment for the live copy to arrive, so the row doesn't look unpaid in between.
            if await save() { try? await Task.sleep(for: .seconds(1)) }
            self.items.removeAll { $0.id == item.id }
        }
        let timer = Task {
            // A little after the Undo button is gone.
            try? await Task.sleep(for: .seconds(ToastCenter.undoSeconds + 0.5))
            guard !Task.isCancelled else { return }
            self.waiting = nil
            await work()
        }
        waiting = (item.id, timer, work)
        return item.id
    }

    /// False when it was already saved.
    func undo(_ id: String) -> Bool {
        guard let waiting, waiting.id == id else { return false }
        waiting.timer.cancel()
        self.waiting = nil
        items.removeAll { $0.id == id }
        return true
    }

    private func saveNow() {
        guard let waiting else { return }
        waiting.timer.cancel()
        self.waiting = nil
        // iOS gives the app a little time to finish this in the background.
        let background = UIApplication.shared.beginBackgroundTask()
        Task {
            await waiting.save()
            if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
        }
    }
}

extension JamiyaPayment {
    static let unsavedPrefix = "cash-"
    /// Paid cash, still with Undo: there is nothing in the database to report yet.
    var isOnlyOnThisPhone: Bool { id.hasPrefix(Self.unsavedPrefix) }
}

extension Jamiya {
    /// With the cash I just marked, so everything on the page already counts it.
    @MainActor var withMarkedCash: Jamiya { showing(JamiyaCash.shared.items) }

    @MainActor func showing(_ items: [JamiyaCash.Item]) -> Jamiya {
        var copy = self
        for item in items where item.jamiyaId == id {
            // Not if they recorded it themselves meanwhile, or it's saved already.
            guard let now = copy.ledger().share(round: item.share.round, member: item.share.memberId),
                  copy.canReceiveCash(now, by: item.receiverId) else { continue }
            var payments = copy.payments ?? [:]
            payments[item.id] = JamiyaPayment(id: item.id, kind: now.isDebt ? .repayment : .share, round: now.round,
                                              memberId: now.memberId, payerId: now.memberId, receiverId: item.receiverId,
                                              method: .cash, status: .confirmed, sentAt: item.markedAt,
                                              answeredAt: item.markedAt, answeredBy: item.receiverId)
            copy.payments = payments
        }
        return copy
    }
}
