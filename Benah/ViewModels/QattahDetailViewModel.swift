// QattahDetailViewModel.swift
// Tasks Q2–Q5 (Ghufran Shehab): one Qattah, for the host and for members.
//   • Equal / custom split: who paid, pay my share, host marks paid (with undo) and reminds unpaid
//   • Target / flexible collection: progress, contribute any amount, host ends the collection
//
// 💳 Paying is SIMULATED (no real money): SimulatedPaySheet + QattahPaymentService save a
// payment record and add the amount to `paid`. The host can also "Mark paid" for cash: once
// the 8-second undo has passed, a cash receipt is saved for the member and they are told.

import Foundation
import Observation

@Observable
@MainActor
final class QattahDetailViewModel {
    let qattahId: String

    private(set) var state: LoadState<Qattah> = .loading
    private(set) var isWorking = false
    var errorMessage: String?

    let session: AppSession
    private var names: [String: String] = [:]

    init(qattahId: String, session: AppSession) {
        self.qattahId = qattahId
        self.session = session
    }

    var uid: String { session.userId ?? "" }

    var qattah: Qattah? { state.value }

    var isHost: Bool { qattah?.hostId == uid }

    var isOpen: Bool { qattah?.status == .open }

    /// Members who still owe money (equal / custom / a finalised receipt), host not included.
    var unpaidIds: [String] {
        guard let qattah, qattah.kind == .equal || qattah.kind == .custom
                || (qattah.kind == .itemised && !qattah.isPicking) else { return [] }
        return qattah.participantIds.filter { $0 != qattah.hostId && !qattah.hasPaid($0) }
    }

    /// What the signed-in member still has to pay (equal / custom).
    var myAmountDue: Money {
        guard let qattah, let share = qattah.shares[uid] else { return .zero }
        let due = share - (qattah.paid[uid] ?? .zero)
        return due > .zero ? due : .zero
    }

    func name(for userId: String) -> String {
        userId == uid ? "You" : (names[userId] ?? "Member")
    }

    // MARK: - Loading

    /// Listens to this one Qattah only (not every Qattah the person is in).
    func start() async {
        do {
            let stream = session.store.listen(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattahId)")
            for try await qattah in stream {
                guard let qattah, qattah.participantIds.contains(uid) else {
                    state = .failed("This Qattah isn't available any more.")
                    continue
                }
                await loadNames(qattah.participantIds)
                state = .loaded(qattah)
            }
        } catch {
            // Removed from it (the rules then refuse to read it) or offline.
            state = .failed("This Qattah isn't available any more.")
        }
    }

    /// Reads every missing name at the same time, not one after another.
    private func loadNames(_ ids: [String]) async {
        let missing = ids.filter { names[$0] == nil }
        guard !missing.isEmpty else { return }
        let store = session.store
        let found = await withTaskGroup(of: (String, String?).self) { group in
            for id in missing {
                group.addTask { (id, try? await store.get(AppUser.self, at: FirestorePath.user(id))?.fullName) }
            }
            var result: [String: String] = [:]
            for await (id, name) in group { if let name { result[id] = name } }
            return result
        }
        names.merge(found) { _, new in new }
    }

    // MARK: - Actions

    var hostName: String {
        guard let qattah else { return "the host" }
        return qattah.hostId == uid ? "yourself" : (names[qattah.hostId] ?? "the host")
    }

    /// What's still missing to reach the target (target collections only).
    var leftToTarget: Money {
        guard let qattah, let target = qattah.target, target > qattah.collected else { return .zero }
        return target - qattah.collected
    }

    /// The last "Mark paid", kept so the host can undo it (change note 2).
    /// `marked` is what was written, so undo can tell if the member paid since.
    private(set) var lastMarked: (userId: String, previous: Money?, marked: Money)?

    /// How long "Undo" is offered before the cash receipt is saved.
    static let undoTime: Duration = .seconds(8)
    /// Saves the cash receipt once the undo time has passed (cancelled by Undo). It keeps
    /// running if the host leaves the page, so the receipt is still saved.
    private var pendingCash: (task: Task<Void, Never>, save: () async -> Void)?

    /// Host: record that a member paid outside the app (cash, transfer).
    func markPaid(_ userId: String) async {
        guard let qattah, isHost, let share = qattah.shares[userId] else { return }
        finishPendingCash() // a previous mark still waiting: save its receipt now
        let previous = qattah.paid[userId]
        // Only this person's entry changes, inside a transaction, so two taps at once can't overwrite each other.
        await perform { try await self.change { $0.paid[userId] = share } }
        guard errorMessage == nil else { return }
        lastMarked = (userId, previous, share)
        let amount = share - (previous ?? .zero)
        // Holds on to this view model until the receipt is saved (at most 8 seconds),
        // so leaving the page doesn't lose it.
        let save: () async -> Void = { await self.saveCashReceipt(for: userId, amount: amount, in: qattah) }
        let task = Task { [weak self] in
            try? await Task.sleep(for: Self.undoTime)
            guard !Task.isCancelled else { return }
            self?.lastMarked = nil
            self?.pendingCash = nil
            await save()
        }
        pendingCash = (task, save)
    }

    /// The undo time is over early (the bar closed, or another mark came): save now.
    private func finishPendingCash() {
        guard let pending = pendingCash else { return }
        pending.task.cancel()
        pendingCash = nil
        lastMarked = nil
        Task { await pending.save() }
    }

    /// The member's cash receipt (shows in their Payment history) and a notification.
    private func saveCashReceipt(for userId: String, amount: Money, in qattah: Qattah) async {
        guard amount > .zero else { return }
        let record = PaymentRecord(id: session.store.newId(), payerId: userId, amount: amount, method: .cash,
                                   module: .qattah, groupId: qattah.id, status: .succeeded, recordedBy: uid)
        do {
            try await session.store.create(record, at: "\(FirestorePath.payments)/\(record.id)")
        } catch {
            errorMessage = "Marked as paid, but the cash receipt couldn't be saved: \(error.localizedDescription)"
            return
        }
        let host = session.currentUser?.fullName ?? "The host"
        try? await session.notifications.send(
            to: [userId], kind: .paymentReceived, module: .qattah,
            title: "\(host) marked you as paid",
            body: "\(qattah.title): \(amount.formatted()) in cash.", groupId: qattah.id,
            referenceId: record.id, from: uid)
    }

    /// Host: undo the last "Mark paid": the member goes back to what they had paid before.
    func undoMarkPaid() async {
        guard isHost, let last = lastMarked else { return }
        pendingCash?.task.cancel()
        pendingCash = nil
        lastMarked = nil
        // Only undo if nothing changed since: if the member paid in the app meanwhile,
        // putting the old value back would erase their payment.
        await perform {
            try await self.change { qattah in
                guard qattah.paid[last.userId] == last.marked else { throw UndoError.changedSince }
                qattah.paid[last.userId] = last.previous
            }
        }
    }

    /// The undo bar went away: the mark stays, and its cash receipt is saved now.
    func clearUndo() { finishPendingCash() }

    /// When the host may remind again (once an hour); nil = now.
    var nextReminder: Date? { qattah?.nextReminder() }

    /// Host: remind everyone who hasn't paid, at most once an hour. All reminders and the
    /// time stamp are saved together: everyone gets one, or nobody does and an error shows
    /// (the rules refuse a Qattah reminder without the stamp). Returns the toast text.
    func remindUnpaid() async -> String? {
        guard let qattah, isHost else { return nil }
        let ids = unpaidIds
        guard !ids.isEmpty else { return nil }
        if let next = qattah.nextReminder() {
            errorMessage = "You can remind them again at \(next.formatted(date: .omitted, time: .shortened))."
            return nil
        }
        var writes = [BatchWrite(path: "\(FirestorePath.qattahs)/\(qattah.id)",
                                 value: ReminderStamp(lastRemindedAt: .now),
                                 serverTimeFields: ["lastRemindedAt"], merge: true)]
        for id in ids {
            let due = (qattah.shares[id] ?? .zero) - (qattah.paid[id] ?? .zero)
            let note = AppNotification(id: session.store.newId(), kind: .reminder, module: .qattah,
                                       title: "Reminder: \(qattah.title)", body: "Your share is \(due.formatted()).",
                                       groupId: qattah.id, fromUserId: uid)
            writes.append(BatchWrite(path: NotificationService.path(id, note.id), value: note))
        }
        var sent = false
        await perform {
            try await self.session.store.writeTogether(writes)
            sent = true
        }
        guard sent else { return nil }
        return "Reminder sent to " + Self.join(ids.map { name(for: $0) })
    }

    /// Only the reminder time, written into the Qattah without touching anything else.
    private struct ReminderStamp: Encodable { let lastRemindedAt: Date }

    /// Host: close the Qattah. Members can no longer pay or contribute; records stay.
    /// Everyone else is told it closed.
    func close() async {
        guard let qattah, isHost else { return }
        var closed = false
        await perform {
            try await self.change { $0.status = .closed }
            closed = true
        }
        guard closed else { return }
        let others = qattah.participantIds.filter { $0 != uid }
        try? await session.notifications.send(
            to: others, kind: .general, module: .qattah,
            title: "\(qattah.title) was closed",
            body: "Payments and contributions are no longer accepted.",
            groupId: qattah.id, from: uid)
    }

    // MARK: - Receipt (R3–R4)

    /// The items the signed-in person ticked.
    var myPicks: Set<String> { Set(qattah?.claims[uid] ?? []) }

    /// What the signed-in person's ticks come to so far (with their part of VAT, service
    /// and discount; items nobody ticked left out).
    var myEstimate: Money { qattah?.estimate(for: uid) ?? .zero }

    /// Tick or untick an item I had. Only my own list changes (the rules check it).
    func togglePick(_ itemId: String) async {
        guard qattah?.isPicking == true else { return }
        let me = uid
        await perform {
            try await self.change { qattah in
                guard qattah.isPicking else { throw ReceiptError.finalised }
                var mine = qattah.claims[me] ?? []
                if let index = mine.firstIndex(of: itemId) { mine.remove(at: index) } else { mine.append(itemId) }
                qattah.claims[me] = mine
            }
        }
    }

    /// Host: everyone has ticked; work out the shares and ask for payment. `choices` says
    /// what happens to each item nobody ticked. The host's own share counts as paid (they
    /// paid the bill). After this it works like a custom split.
    func finalise(_ choices: [String: Qattah.UnclaimedChoice] = [:]) async {
        guard let qattah, isHost, qattah.isPicking else { return }
        await perform {
            let saved = try await self.session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattah.id)") { qattah in
                guard qattah.isPicking else { throw ReceiptError.finalised }
                // Checked on the newest copy: someone may have unticked an item just now.
                guard qattah.resolveUnclaimed(choices) else { throw ReceiptError.unclaimed }
                let shares = qattah.itemisedShares()
                let total = shares.values.reduce(.zero, +)
                guard total > .zero else { throw ReceiptError.nothingToPay }
                qattah.shares = shares
                qattah.total = total // smaller than the bill when an item was left out
                qattah.paid[qattah.hostId] = shares[qattah.hostId] ?? .zero
            }
            for id in saved.participantIds where id != saved.hostId {
                let share = saved.shares[id] ?? .zero
                guard share > .zero else { continue }
                try? await self.session.notifications.send(
                    to: [id], kind: .paymentDue, module: .qattah,
                    title: "Your share of \(saved.title) is ready",
                    body: "\(share.formatted()) for the items you had.", groupId: saved.id, from: self.uid)
            }
        }
    }

    private enum ReceiptError: LocalizedError {
        case finalised, unclaimed, nothingToPay
        var errorDescription: String? {
            switch self {
            case .finalised: "The host has already finalised this receipt."
            case .unclaimed: "The ticks changed just now. Check the items nobody ticked and try again."
            case .nothingToPay: "Every item is left out, so there is nothing to pay."
            }
        }
    }

    // MARK: - Helpers

    /// Reads the newest copy, applies `edit` and saves it as one transaction
    /// (if someone else saved in between, Firestore runs `edit` again on their copy).
    private func change(_ edit: @escaping @Sendable (inout Qattah) throws -> Void) async throws {
        _ = try await session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattahId)") { try edit(&$0) }
    }

    private enum UndoError: LocalizedError {
        case changedSince
        var errorDescription: String? { "Can't undo: they've paid since." }
    }

    private func perform(_ work: @escaping () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await work()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// ["Ahmed", "Noor", "Ali"] → "Ahmed, Noor and Ali"
    private static func join(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}
