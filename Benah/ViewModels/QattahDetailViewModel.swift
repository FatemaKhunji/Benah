// QattahDetailViewModel.swift
// Tasks Q2–Q5 (Ghufran Shehab): one Qattah, for the host and for members.
//   • Equal / custom split: who paid, pay my share, host marks paid (with undo) and reminds
//     one person or everyone unpaid
//   • Closing: once someone has paid, the host asks; it closes when they have all agreed
//   • Target / flexible collection: progress, contribute any amount, host ends the collection;
//     members can leave it, or hide how much they gave
//
// 💳 Paying is SIMULATED (no real money): SimulatedPaySheet + QattahPaymentService save a
// payment record and add the amount to `paid`. The host can also "Mark paid" for cash: nothing
// is saved while Undo is offered (8 seconds), the person only looks paid on this phone. Then
// `paid` and the member's cash receipt are saved together and they are told (like JamiyaCash).

import Foundation
import Observation
import UIKit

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

    /// With the cash I just marked, so everything on the page already counts it.
    var qattah: Qattah? {
        guard let saved = state.value else { return nil }
        return showing(saved)
    }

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

    /// A receipt: why I can't pay (again) yet. Nil when nothing is in the way.
    var payAgainProblem: String? {
        guard let waiting = myWaitingPayment else { return nil }
        return "You've already paid \(waiting.amount.formatted()). You can pay again once \(hostName) has checked it."
    }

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
                guard let qattah, qattah.currentIds.contains(uid) else {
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

    /// Cash I marked: who, and how much they still owed.
    struct CashMark: Equatable {
        let id = UUID()
        let userId: String
        let amount: Money
    }

    /// Marked, and not in the live copy of the Qattah yet: they only look paid on this phone.
    private(set) var cashMarks: [CashMark] = []
    /// The last "Mark paid", while the host can still undo it (change note 2).
    private(set) var lastMarked: CashMark?
    /// Saves `lastMarked` when the time for Undo is over.
    private var undoTimer: Task<Void, Never>?
    /// The save that is running now: true when it worked.
    private var savingCash: Task<Bool, Never>?

    /// How long "Undo" is offered before anything is saved.
    static let undoTime: Duration = .seconds(8)

    /// The Qattah as if the cash I marked was saved already.
    func showing(_ qattah: Qattah) -> Qattah {
        var copy = qattah
        for mark in cashMarks {
            // Not if it's saved already, or they recorded a payment themselves meanwhile.
            try? QattahPaymentService.applyCash(mark.amount, from: mark.userId, by: uid, to: &copy)
        }
        return copy
    }

    /// Host: record that a member paid outside the app (cash, transfer).
    func markPaid(_ userId: String) async {
        // The one before: its Undo is gone. Again if another tap got in while we waited,
        // or that mark would never be saved.
        repeat { await saveCash() } while lastMarked != nil
        guard let qattah, isHost, let share = qattah.shares[userId] else { return }
        let amount = share - (qattah.paid[userId] ?? .zero)
        var check = qattah
        do { try QattahPaymentService.applyCash(amount, from: userId, by: uid, to: &check) } catch {
            errorMessage = error.qattahText
            return
        }
        let mark = CashMark(userId: userId, amount: amount)
        cashMarks.append(mark)
        lastMarked = mark
        undoTimer = Task {
            try? await Task.sleep(for: Self.undoTime)
            guard !Task.isCancelled else { return }
            await saveCash()
        }
    }

    /// Undo is over (time passed, the page or the app is left, or something else needs the
    /// newest amounts): save the mark and its receipt now. False when it couldn't be saved
    /// (`errorMessage` says why).
    @discardableResult
    func saveCash() async -> Bool {
        guard let mark = lastMarked else {
            // Nothing to save, or it's being saved right now: wait for that.
            return await savingCash?.value ?? true
        }
        lastMarked = nil
        undoTimer?.cancel()
        undoTimer = nil
        // Its own task: not cancelled with the timer or the page that asked for it.
        let saving = Task { await save(mark) }
        savingCash = saving
        let saved = await saving.value
        if savingCash == saving { savingCash = nil }
        return saved
    }

    private func save(_ mark: CashMark) async -> Bool {
        // iOS gives the app a little time to finish this in the background.
        let background = UIApplication.shared.beginBackgroundTask()
        defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
        do {
            try await QattahPaymentService(session: session).markPaid(mark.userId, amount: mark.amount, in: qattahId)
            // A moment for the live copy to arrive, so they don't look unpaid in between.
            Task {
                try? await Task.sleep(for: .seconds(1))
                cashMarks.removeAll { $0 == mark }
            }
            return true
        } catch {
            cashMarks.removeAll { $0 == mark }
            errorMessage = error.qattahText
            return false
        }
    }

    /// Host: undo the last "Mark paid". It wasn't saved yet, so it simply never is.
    /// False when it was too late.
    func undoMarkPaid() -> Bool {
        guard let mark = lastMarked else { return false }
        undoTimer?.cancel()
        undoTimer = nil
        lastMarked = nil
        cashMarks.removeAll { $0 == mark }
        return true
    }

    // MARK: Marked as paid by mistake (once Undo is over)

    /// Host: someone counts as paid, so I can open their payment and report a mistake. Not while Undo is
    /// still offered: its receipt isn't saved yet.
    func canReportPaid(_ userId: String) -> Bool {
        guard let qattah, isHost, userId != uid, lastMarked?.userId != userId else { return false }
        return (qattah.paid[userId] ?? .zero) > .zero
    }

    /// Their receipt is still being saved: it's about to be there.
    func isSavingReceipt(for userId: String) -> Bool { cashMarks.contains { $0.userId == userId } }

    /// Everything I got from them here, newest first.
    func receipts(of userId: String) async throws -> [PaymentRecord] {
        let saved = try await session.store.list(PaymentRecord.self, in: FirestorePath.payments, whereField: "recordedBy", equals: uid)
            .filter { $0.groupId == qattahId && $0.payerId == userId && $0.status == .succeeded }
        return (saved + (qattah?.confirmedPayments(of: userId, notIn: saved) ?? [])).sorted { $0.createdAt > $1.createdAt }
    }

    /// Report a real stored receipt. Never fabricate a payment for historical data.
    func receiptToReport(for userId: String) async -> PaymentRecord? {
        guard isHost, !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        return try? await receipts(of: userId).first { canReport($0) }
    }

    /// Not one Benah's team decided: that's final.
    func canReport(_ receipt: PaymentRecord) -> Bool {
        guard let qattah else { return false }
        return !(qattah.payments?[receipt.id].map(qattah.decidedByBenah) ?? false)
    }

    // MARK: Reminders (splits only: a collection is voluntary)

    /// userId → when I last reminded them.
    private var reminded: [String: Date] = [:]

    /// Host: follows the reminder times, so every device of mine shows the same.
    func followReminders() async {
        guard isHost, qattah?.isCollection == false else { return }
        do {
            for try await items in session.store.listen(QattahReminder.self, in: FirestorePath.qattahReminders(of: qattahId)) {
                for item in items { reminded[item.id] = item.lastSentAt }
            }
        } catch {
            // The rules on the server don't know these yet: reminding still works (see below).
        }
    }

    /// When this person may be reminded again (once an hour each); nil = now.
    func nextReminder(for userId: String, now: Date = .now) -> Date? {
        // `lastRemindedAt` is from older versions, which reminded everyone at once.
        guard let last = [reminded[userId], qattah?.lastRemindedAt].compactMap({ $0 }).max() else { return nil }
        let next = last.addingTimeInterval(Qattah.reminderGap)
        return next > now ? next : nil
    }

    /// Who a reminder would go to now.
    var remindableIds: [String] {
        isHost && isOpen ? unpaidIds.filter { nextReminder(for: $0) == nil } : []
    }

    /// Host: remind one person, or everyone who hasn't paid (nil). Each at most once an hour:
    /// their stamp and notification are saved together, so nobody gets two. Returns the toast text.
    func remind(_ userId: String? = nil) async -> String? {
        guard let qattah, isHost, isOpen, !isWorking else { return nil }
        let unpaid = unpaidIds.filter { userId == nil || $0 == userId }
        let ids = unpaid.filter { nextReminder(for: $0) == nil }
        guard !ids.isEmpty else {
            if let next = unpaid.compactMap({ nextReminder(for: $0) }).min() {
                errorMessage = "You can remind them again at \(next.formatted(date: .omitted, time: .shortened))."
            }
            return nil
        }
        isWorking = true
        defer { isWorking = false }
        var sent: [String] = []
        for (place, id) in ids.enumerated() {
            switch await remindOne(id, in: qattah) {
            case .sent: sent.append(id)
            case .tooSoon: break
            case .failed(let error): errorMessage = error.qattahText
            case .notLive:
                do {
                    try await remindTogether(Array(ids[place...]), in: qattah)
                    sent += ids[place...]
                } catch { errorMessage = error.qattahText }
                return sent.isEmpty ? nil : remindedText(sent)
            }
        }
        if sent.isEmpty, errorMessage == nil { return "Already reminded less than an hour ago" }
        return sent.isEmpty ? nil : remindedText(sent)
    }

    private func remindedText(_ ids: [String]) -> String { "Reminder sent to " + Self.join(ids.map { name(for: $0) }) }

    private enum RemindOutcome {
        case sent, tooSoon, failed(Error)
        /// The rules on the server don't have a time per person yet.
        case notLive
    }

    private func remindOne(_ id: String, in qattah: Qattah) async -> RemindOutcome {
        let path = "\(FirestorePath.qattahReminders(of: qattah.id))/\(id)"
        let note = reminderNote(for: id, in: qattah)
        // Refused can also mean the Qattah was being saved at that moment, so it's tried twice.
        for isLast in [false, true] {
            do {
                try await session.store.writeTogether([
                    BatchWrite(path: path, value: QattahReminder(id: id, lastSentAt: .now, sentBy: uid),
                               serverTimeFields: ["lastSentAt"]),
                    BatchWrite(path: NotificationService.path(id, note.id), value: note),
                ])
                reminded[id] = .now
                return .sent
            } catch let error as NSError where error.isPermissionDenied {
                do {
                    if let last = try await session.store.get(QattahReminder.self, at: path) {
                        reminded[id] = last.lastSentAt // from another device of mine
                        if nextReminder(for: id) != nil { return .tooSoon }
                    }
                } catch let error as NSError where error.isPermissionDenied {
                    return .notLive
                } catch {
                    return .failed(error)
                }
                if isLast { return .failed(error) }
                try? await Task.sleep(for: .milliseconds(300))
            } catch {
                return .failed(error)
            }
        }
        return .tooSoon
    }

    private func reminderNote(for id: String, in qattah: Qattah) -> AppNotification {
        let due = (qattah.shares[id] ?? .zero) - (qattah.paid[id] ?? .zero)
        let hasntChosen = qattah.isPicking && qattah.shares[id] == nil
        return AppNotification(id: session.store.newId(), kind: .reminder, module: .qattah,
                               title: hasntChosen ? "Choose what you had in \(qattah.title)"
                                                  : "Your share of \(qattah.title) is still to pay",
                               body: hasntChosen ? "Then pay for your items." : "You owe \(due.formatted()).",
                               groupId: qattah.id, fromUserId: uid)
    }

    /// The older way: one time for the whole Qattah, saved with all the reminders.
    private func remindTogether(_ ids: [String], in qattah: Qattah) async throws {
        var writes = [BatchWrite(path: "\(FirestorePath.qattahs)/\(qattah.id)",
                                 value: ReminderStamp(lastRemindedAt: .now),
                                 serverTimeFields: ["lastRemindedAt"], merge: true)]
        for id in ids {
            let note = reminderNote(for: id, in: qattah)
            writes.append(BatchWrite(path: NotificationService.path(id, note.id), value: note))
        }
        try await session.store.writeTogether(writes)
    }

    /// Only the reminder time, written into the Qattah without touching anything else.
    private struct ReminderStamp: Encodable { let lastRemindedAt: Date }

    /// Host: ask everyone who paid if it can be closed. Returns the toast text.
    func askToClose() async -> String? {
        guard await saveCash() else { return nil } // counted before anyone is asked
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
            await tell(saved.currentIds, .general, "\(saved.title) was closed", "Everyone who paid agreed.")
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
        guard await saveCash() else { return false } // a closed Qattah takes no more payments
        guard let qattah, isHost else { return false }
        var closed = false
        await perform {
            try await self.change { try $0.close() }
            closed = true
        }
        guard closed else { return false }
        let others = qattah.currentIds.filter { $0 != uid }
        try? await session.notifications.send(
            to: others, kind: .general, module: .qattah,
            title: "\(qattah.title) was closed",
            body: "Payments and contributions are no longer accepted.",
            groupId: qattah.id, from: uid)
        return true
    }

    /// What the last change of people did, so it can be undone.
    struct PeopleChange { let before: Qattah, after: Qattah, removed: [String] }
    private(set) var lastPeopleChange: PeopleChange?

    /// Host: add or remove people, until someone else pays. `shares` is for a custom split.
    /// `known`: who was in it on the screen, so someone who just joined with the code stays.
    /// Returns true when it was saved.
    func setPeople(_ others: [String], shares: [String: Money]? = nil, known: [String]? = nil) async -> Bool {
        guard isHost else { return false }
        // People can't change once someone paid.
        guard await saveCash() else {
            (peopleError, errorMessage) = (errorMessage, nil) // shown in the sheet that asked
            return false
        }
        let path = "\(FirestorePath.qattahs)/\(qattahId)"
        lastPeopleChange = nil
        isWorking = true
        defer { isWorking = false }
        do {
            // Tried on the newest copy first, so nobody is told about a change that can't be made.
            guard let before = try await session.store.get(Qattah.self, at: path) else { throw DataStoreError.notFound }
            var after = before
            try after.setPeople(others, customShares: shares, known: known)
            // Under review: the host can still take people out, but not add anyone.
            if !Set(after.currentIds).isSubset(of: before.currentIds) {
                try await GroupReview.ensureOpen(qattahId, store: session.store)
            }
            let removed = before.currentIds.filter { !after.currentIds.contains($0) }
            // Those removed are told first, while they're still in it (the rules only allow
            // notifications inside a group).
            await tell(removed, .general, "You were removed from \(before.title)", "You don't need to do anything.")
            let saved = try await session.store.update(Qattah.self, at: path) { try $0.setPeople(others, customShares: shares, known: known) }
            // Only if nobody else changed it in between: then `before` is really what was there.
            // (People added in the same save were already invited, so that isn't undone.)
            if !removed.isEmpty, Set(after.currentIds).isSubset(of: before.currentIds), before.canUndoRemoving(removed), saved.participantIds == after.participantIds,
               saved.shares == after.shares, saved.invitedIds == after.invitedIds {
                lastPeopleChange = PeopleChange(before: before, after: saved, removed: removed)
            }
            await tellAbout(from: before, to: after, returned: false)
            return true
        } catch {
            peopleError = error.qattahText
            return false
        }
    }

    /// Host: take one person out. Custom splits need new amounts, so they use Edit people.
    func canRemove(_ userId: String) -> Bool {
        guard let qattah, isHost, qattah.canEditPeople, qattah.kind != .custom, userId != qattah.hostId else { return false }
        return qattah.waitingPayment(of: userId) == nil && qattah.currentIds.count > 2 && qattah.currentIds.contains(userId)
    }

    func remove(_ userId: String) async -> Bool {
        guard let qattah, canRemove(userId) else { return false }
        let saved = await setPeople(qattah.currentIds.filter { $0 != userId && $0 != qattah.hostId }, known: qattah.currentIds)
        if let problem = peopleError {
            peopleError = nil
            errorMessage = problem
        }
        return saved
    }

    /// What removing these people means, for the confirmation.
    func removingNote(_ userIds: [String]) -> String {
        guard let qattah else { return "" }
        let who = userIds.count == 1 ? "They" : "They all"
        var text = "\(who) can't open \(qattah.title) any more, and they are told."
        if qattah.kind == .equal { text += " The total is divided again between the others." }
        if !qattah.canUndoRemoving(userIds) {
            text += qattah.isCollection ? " To come back they need a new invitation, so this can't be undone."
                : " The items they chose are free for the others, so this can't be undone."
        }
        return text
    }

    /// Host: put back who was just removed, with the same shares, unless it changed since.
    func undo(_ change: PeopleChange) async throws {
        // Putting someone back is adding them, so not while it's under review.
        try await GroupReview.ensureOpen(qattahId, store: session.store)
        _ = try await session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattahId)") {
            try $0.undoPeople(change.before, change.after)
        }
        if lastPeopleChange?.after == change.after { lastPeopleChange = nil }
        await tellAbout(from: change.after, to: change.before, returned: true)
    }

    /// Tells who was added, and whose share changed.
    private func tellAbout(from before: Qattah, to after: Qattah, returned: Bool) async {
        let added = after.currentIds.filter { !before.currentIds.contains($0) }
        let host = session.currentUser?.fullName ?? "Someone"
        if after.isCollection {
            await tell(added, .invitation, "\(host) invited you to \(after.title)", "Accept or decline. Giving is voluntary.")
            return
        }
        await tell(added, .paymentDue, returned ? "You're back in \(after.title)" : "\(host) added you to \(after.title)",
                   after.isPicking ? "Choose what you had and pay." : "Your share is ready to pay.")
        for id in after.participantIds where !added.contains(id) && before.shares[id] != after.shares[id] {
            await tell([id], .general, "Your share of \(after.title) changed",
                       "It is now \((after.shares[id] ?? .zero).formatted()).")
        }
    }

    // MARK: Join code

    /// Host: the code to share, while people can still join.
    var joinCode: String? { isHost ? qattah?.openJoinCode : nil }

    /// Host: a Qattah from before there were codes gets one now. Offline it simply stays without.
    func addJoinCodeIfMissing() async {
        guard let qattah, isHost, qattah.joinCode == nil else { return }
        try? await QattahInvitationService(session: session).addJoinCode(to: qattah)
    }

    // MARK: Leaving, and hiding my amount (collections)

    /// Not while my payment waits for the host: `leaveProblem` says so.
    var canLeave: Bool { qattah?.canLeave(uid) ?? false }
    var leaveProblem: String? {
        myWaitingPayment == nil ? nil : Qattah.LeaveError.paymentWaiting.errorDescription
    }

    /// What stays, for the confirmation.
    var leavingNote: String {
        let gave = qattah?.paid[uid] ?? .zero
        let stays = gave > .zero ? " The \(gave.formatted()) you gave stays in it and in your payment history. It isn't paid back." : ""
        return "Are you sure you want to leave this collection? You won't see it any more.\(stays)"
    }

    /// Returns true when I left. The page then closes; the toast offers Undo.
    func leave() async -> Bool {
        var left = false
        await perform {
            try await QattahInvitationService(session: self.session).leave(self.qattahId)
            left = true
        }
        return left
    }

    var hidesMyAmount: Bool { qattah?.hidesAmount(uid) ?? false }
    /// Everyone who is in a collection, the host too.
    var canHideAmount: Bool {
        guard let qattah else { return false }
        return qattah.isCollection && (isHost || qattah.joinedIds.contains(uid))
    }

    /// Returns the toast text when it was saved.
    func setHidesMyAmount(_ hides: Bool) async -> String? {
        let me = uid
        var saved = false
        await perform {
            try await self.change { $0.setHidesAmount(hides, for: me) }
            saved = true
        }
        guard saved else { return nil }
        return hides ? "Your amount is hidden" : "Your amount is shown"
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

    /// What I confirmed with "Confirm your items": from then on I can add more, not take any back.
    private var confirmedFloor: [String: Int] = [:]

    /// Member: keep what I chose, so nobody else (the host included) can pick the same items
    /// before I pay. Returns true when it is saved (or there is nothing new to keep).
    func reserveChoice() async -> Bool {
        guard !isHost, hasNewChoice else { return true }
        let me = uid, choice = myChoice
        var saved = false
        await perform {
            try await self.change { qattah in
                guard qattah.status == .open else { throw QattahPaymentError.closed }
                _ = try qattah.choose(choice, by: me)
            }
            saved = true
        }
        if saved {
            draft = [:]
            confirmedFloor = choice
        }
        return saved
    }

    /// Called when I confirm my items (before paying, or for the host when they are saved).
    func lockChoice() { confirmedFloor = myChoice }

    /// The least and most I can choose. Nobody, the host included, can take back items they
    /// confirmed: what is saved (also after leaving and coming back) is the least.
    func range(of item: ReceiptItem) -> ClosedRange<Int> {
        guard let qattah else { return 0...0 }
        let most = qattah.partsLeft(of: item, besides: uid)
        let least = max(qattah.parts(of: item, by: uid), confirmedFloor[item.id] ?? 0)
        return min(least, most)...most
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
        if saved {
            draft = [:]
            confirmedFloor = choice
        }
        return saved
    }

    // MARK: - Helpers

    /// Reads the newest copy, applies `edit` and saves it as one transaction
    /// (if someone else saved in between, Firestore runs `edit` again on their copy).
    private func change(_ edit: @escaping @Sendable (inout Qattah) throws -> Void) async throws {
        _ = try await session.store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(qattahId)") { try edit(&$0) }
    }

    private func perform(_ work: @escaping () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await work()
        } catch {
            errorMessage = error.qattahText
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

extension Error {
    /// What went wrong, in plain words. The server's own refusal text means nothing to people.
    var qattahText: String {
        (self as NSError).isPermissionDenied ? "Benah couldn't save this change. Try again later." : localizedDescription
    }
}
