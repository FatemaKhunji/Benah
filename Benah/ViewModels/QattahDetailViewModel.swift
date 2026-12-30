// QattahDetailViewModel.swift
// Tasks Q2–Q5 (Ghufran Shehab): one Qattah, for the host and for members.
//   • Equal / custom split: who paid, pay my share, host marks paid (with undo) and reminds unpaid
//   • Closing: once someone has paid, the host asks; it closes when they have all agreed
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
    /// Why "Edit people" couldn't save (shown in its own sheet).
    var peopleError: String?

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

    /// Members who still have to pay (receipt: who haven't chosen anything), host not included.
    var unpaidIds: [String] {
        guard let qattah, qattah.kind == .equal || qattah.kind == .custom || qattah.kind == .itemised else { return [] }
        // Someone whose payment is waiting for the host has paid, as far as they can do anything.
        return qattah.participantIds.filter {
            $0 != qattah.hostId && !qattah.hasPaid($0) && qattah.waitingPayment(of: $0) == nil
        }
    }

    /// Payments waiting for me to check (I'm the host).
    var paymentsToCheck: [QattahPayment] { isHost ? (qattah?.waitingPayments ?? []) : [] }

    /// The payment I recorded that the host hasn't answered, and the one they said didn't arrive.
    var myWaitingPayment: QattahPayment? { qattah?.waitingPayment(of: uid) }
    var myRefusedPayment: QattahPayment? { qattah?.refusedPayment(of: uid) }

    /// What the signed-in member still has to pay (equal / custom).
    var myAmountDue: Money {
        // Less what I already recorded and the host hasn't answered yet.
        qattah?.stillToRecord(uid) ?? .zero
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
                noticeConfirmedPayments(in: qattah)
            }
        } catch {
            // Removed from it (the rules then refuse to read it) or offline.
            state = .failed("This Qattah isn't available any more.")
        }
    }

    /// My payments the host has confirmed. A new one counts towards my monthly limit, so the
    /// limit check runs on my phone (the host's phone only saves the answer).
    private var confirmedSeen: Set<String>?

    private func noticeConfirmedPayments(in qattah: Qattah) {
        let confirmed = Set((qattah.payments ?? [:]).values
            .filter { $0.payerId == uid && $0.status == .confirmed }.map(\.id))
        if let seen = confirmedSeen, !confirmed.subtracting(seen).isEmpty {
            Task { await SpendingLimitAlert.check(session: session) }
        }
        confirmedSeen = confirmed
    }

    /// Reads every missing name at the same time, not one after another.
    private func loadNames(_ ids: [String]) async {
        let missing = ids.filter { names[$0] == nil }
        guard !missing.isEmpty else { return }
        let store = session.store
        let found = await withTaskGroup(of: (String, String?).self) { group in
            for id in missing {
                group.addTask {
                    do {
                        // No profile any more: that person deleted their account.
                        let user = try await store.get(AppUser.self, at: FirestorePath.user(id))
                        return (id, user?.fullName ?? "Deleted member")
                    } catch {
                        return (id, nil)
                    }
                }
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
        guard let qattah, isHost, !qattah.isPicking, let share = qattah.shares[userId],
              qattah.waitingPayment(of: userId) == nil else { return }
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
            title: "\(host) marked you as paid in \(qattah.title)",
            body: "You gave \(amount.formatted()) in cash.", groupId: qattah.id,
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
                                       title: qattah.isPicking ? "Choose what you had in \(qattah.title)"
                                                               : "Your share of \(qattah.title) is still to pay",
                                       body: qattah.isPicking ? "Then pay for your items." : "You owe \(due.formatted()).",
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

    /// Host: ask everyone who paid if it can be closed. Returns the toast text.
    func askToClose() async -> String? {
        guard let qattah, isHost else { return nil }
        let ids = qattah.stillToAgree
        guard !ids.isEmpty, qattah.nextCloseRequest() == nil else { return nil }
        var asked = false
        await perform {
            try await self.change { try $0.askToClose() }
            asked = true
        }
        guard asked else { return nil }
        let host = session.currentUser?.fullName ?? "The host"
        try? await session.notifications.send(
            to: ids, kind: .general, module: .qattah,
            title: "\(host) asks to close \(qattah.title)",
            body: "You've paid, so it only closes if you agree. Open it to answer.",
            groupId: qattah.id, from: uid)
        return "Asked " + Self.join(ids.map { name(for: $0) })
    }

    /// Someone who paid: agree to close it, or keep it open. The last yes closes it.
    /// Returns the toast text when the answer was saved.
    func answerClose(_ agrees: Bool) async -> String? {
        guard let qattah else { return nil }
        let me = uid
        let path = "\(FirestorePath.qattahs)/\(qattahId)"
        let store = session.store
        var saved: Qattah?
        await perform {
            do {
                saved = try await store.update(Qattah.self, at: path) { try $0.answerClose(agrees, by: me) }
            } catch let error as NSError where agrees && error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
                // The rules don't let a member close it (an older version is live): the yes is
                // saved alone, and the host's app closes it.
                saved = try await store.update(Qattah.self, at: path) { try $0.answerClose(agrees, by: me, closing: false) }
            }
        }
        guard let saved else { return nil }
        if saved.status == .closed {
            await tell(saved.participantIds, .general, "\(saved.title) was closed", "Everyone who paid agreed.")
            return "Everyone agreed, so it's closed"
        }
        let name = session.currentUser?.fullName ?? "A member"
        await tell([qattah.hostId], .general,
                   agrees ? "\(name) agreed to close \(qattah.title)" : "\(name) wants to keep \(qattah.title) open",
                   agrees ? "It closes by itself once everyone who paid agrees." : "It stays open for now.")
        return agrees ? "You agreed to close it" : "It stays open"
    }

    /// "Sara and Ali": who paid and hasn't agreed to close it yet.
    var stillToAgreeNames: String { Self.join((qattah?.stillToAgree ?? []).map { name(for: $0) }) }

    /// Host: close the Qattah. Members can no longer pay or contribute; records stay.
    /// Everyone else is told it closed. Refused while someone who paid hasn't agreed
    /// (checked on the newest copy). Returns true when it closed.
    @discardableResult
    func close() async -> Bool {
        guard let qattah, isHost else { return false }
        var closed = false
        await perform {
            try await self.change { try $0.close() }
            closed = true
        }
        guard closed else { return false }
        let others = qattah.participantIds.filter { $0 != uid }
        try? await session.notifications.send(
            to: others, kind: .general, module: .qattah,
            title: "\(qattah.title) was closed",
            body: "Payments and contributions are no longer accepted.",
            groupId: qattah.id, from: uid)
        return true
    }

    /// Host: add or remove people, until someone else pays. `shares` is for a custom split.
    /// Returns true when it was saved.
    func setPeople(_ others: [String], shares: [String: Money]? = nil) async -> Bool {
        guard isHost else { return false }
        let path = "\(FirestorePath.qattahs)/\(qattahId)"
        isWorking = true
        defer { isWorking = false }
        do {
            // Tried on the newest copy first, so nobody is told about a change that can't be made.
            guard let before = try await session.store.get(Qattah.self, at: path) else { throw DataStoreError.notFound }
            var after = before
            try after.setPeople(others, customShares: shares)
            let removed = before.participantIds.filter { !after.participantIds.contains($0) }
            let added = after.participantIds.filter { !before.participantIds.contains($0) }
            // Those removed are told first, while they're still in it (the rules only allow
            // notifications inside a group).
            await tell(removed, .general, "You were removed from \(before.title)", "You don't need to do anything.")
            _ = try await session.store.update(Qattah.self, at: path) { try $0.setPeople(others, customShares: shares) }

            let host = session.currentUser?.fullName ?? "Someone"
            if after.isCollection {
                await tell(added, .invitation, "\(host) invited you to \(after.title)",
                                "Accept or decline. Giving is voluntary.")
            } else {
                await tell(added, .paymentDue, "\(host) added you to \(after.title)",
                                after.isPicking ? "Choose what you had and pay." : "Your share is ready to pay.")
                for id in after.participantIds where !added.contains(id) && before.shares[id] != after.shares[id] {
                    await tell([id], .general, "Your share of \(after.title) changed",
                                    "It is now \((after.shares[id] ?? .zero).formatted()).")
                }
            }
            return true
        } catch {
            peopleError = error.localizedDescription
            return false
        }
    }

    private func tell(_ ids: [String], _ kind: AppNotification.Kind, _ title: String, _ body: String) async {
        let others = ids.filter { $0 != uid }
        guard !others.isEmpty else { return }
        try? await session.notifications.send(to: others, kind: kind, module: .qattah, title: title, body: body,
                                              groupId: qattahId, from: uid)
    }

    // MARK: - Receipt (R3–R4): choose what I had, then pay (host: confirm)

    /// What I'm choosing now, not saved yet: item id → parts.
    private var draft: [String: Int] = [:]

    /// The least and most I can choose. A member can't take back what they paid for.
    func range(of item: ReceiptItem) -> ClosedRange<Int> {
        guard let qattah else { return 0...0 }
        let most = qattah.partsLeft(of: item, besides: uid)
        return min(isHost ? 0 : qattah.parts(of: item, by: uid), most)...most
    }

    /// My choice for this item. Always within what's still free, even if someone else took
    /// some while I was choosing.
    func chosenParts(of item: ReceiptItem) -> Int {
        let range = range(of: item)
        return min(max(draft[item.id] ?? qattah?.parts(of: item, by: uid) ?? 0, range.lowerBound), range.upperBound)
    }

    func setParts(_ parts: Int, of item: ReceiptItem) {
        let range = range(of: item)
        draft[item.id] = min(max(parts, range.lowerBound), range.upperBound)
    }

    /// One more or one less piece. If less than a piece is left, it takes that.
    func step(_ item: ReceiptItem, by pieces: Int) {
        setParts(chosenParts(of: item) + pieces * ReceiptItem.partsPerPiece, of: item)
    }

    /// Everything I've chosen: item id → parts.
    var myChoice: [String: Int] {
        var choice: [String: Int] = [:]
        for item in qattah?.items ?? [] {
            let parts = chosenParts(of: item)
            if parts > 0 { choice[item.id] = parts }
        }
        return choice
    }

    /// Something differs from what I saved.
    var hasNewChoice: Bool { myChoice != (qattah?.picks[uid] ?? [:]) }

    /// What my choice comes to, and what I still have to pay for it.
    var myChoiceCost: (share: Money, due: Money) {
        guard var copy = qattah, let due = try? copy.choose(myChoice, by: uid) else { return (.zero, .zero) }
        return (copy.shares[uid] ?? .zero, due)
    }

    /// Member (not the host): record a payment for the host to check. Returns what the pay sheet
    /// shows on its last screen.
    /// On a receipt, `choice` is what I had.
    func recordPayment(_ amount: Money, method: PaymentRecord.Method, for choice: [String: Int]? = nil,
                       reference: String?, screenshot: String?) async throws -> PaymentRecord {
        let payment = try await QattahPaymentService(session: session)
            .send(amount, into: qattahId, method: method, for: choice, reference: reference, screenshotBase64: screenshot)
        if choice != nil { draft = [:] }
        return PaymentRecord(id: payment.id, payerId: payment.payerId, amount: payment.amount, method: payment.method,
                             module: .qattah, groupId: qattahId, status: .processing, reference: reference)
    }

    /// Host: "I received it" / "I didn't receive it". Returns true when it was saved.
    func answerPayment(_ paymentId: String, received: Bool) async -> Bool {
        var saved = false
        await perform {
            try await QattahPaymentService(session: self.session).answer(paymentId, received: received, in: self.qattahId)
            saved = true
        }
        return saved
    }

    /// Host: confirm what I had. The money goes to the host (they paid the bill), so their
    /// part counts as paid. Returns true when it was saved.
    func confirmChoice() async -> Bool {
        guard isHost, hasNewChoice else { return false }
        let me = uid, choice = myChoice
        var saved = false
        await perform {
            try await self.change { qattah in
                guard qattah.status == .open else { throw QattahPaymentError.closed }
                _ = try qattah.choose(choice, by: me)
                qattah.paid[me] = qattah.shares[me]
            }
            saved = true
        }
        if saved { draft = [:] }
        return saved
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

extension Qattah {
    /// What nobody has chosen yet: "1 left", "½ left", "All chosen".
    /// nil for older receipts the host divided: nobody chose from those.
    func leftText(of item: ReceiptItem) -> String? {
        guard isPicking else { return nil }
        let left = partsLeft(of: item)
        return left == 0 ? "All chosen" : "\(ReceiptItem.text(parts: left)) left"
    }
}
