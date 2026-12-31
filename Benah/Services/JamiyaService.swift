// JamiyaService.swift
// Every change a Jam'iya screen makes is saved here, so the screens stay simple
// and all the rules (who can do what, when) live in one place.
//
// 📘 Learning note
// Every change goes through `change(_:)`, a Firestore transaction: it reads the NEWEST
// copy, applies the edit and saves it in one step. If another member saves at the same
// moment (two people paying, or picking turns), Firestore re-runs the edit on their
// newer copy instead of overwriting it, so nobody's change is lost.
//
// Tasks: J2 create · J3 invite · J4 turns & start · J5 join with code ·
//        J6 leave · J7 start, remind · J8 direct swap · J9 group swap
// Payments, debts and moving to the next round: JamiyaService+Payments.swift

import Foundation

enum JamiyaError: LocalizedError, Equatable {
    case notFound, turnTaken, full, alreadyMember, notHost, notReady, alreadyPaid
    case swapNotPossible, requestClosed, pendingRequest, alreadyStarted
    case tooFewPlaces(Int)
    case notInvited, turnChangeClosed, chooseTurnFirst, swapConflict
    case proofNeeded, paymentWaiting, debtBlocksEarlierTurn, joinFirst
    case payOwnFirst, detailsLocked, closed, invalidName

    var errorDescription: String? {
        switch self {
        case .notFound: "This Jam'iya couldn't be found"
        case .turnTaken: "That turn was just taken. Pick another"
        case .full: "This Jam'iya is full"
        case .alreadyMember: "You're already in this Jam'iya"
        case .notHost: "Only the host can do this"
        case .notReady: "Every member needs to join and choose a turn first"
        case .alreadyPaid: "This has already been paid"
        case .swapNotPossible: "These turns can't be swapped any more"
        case .requestClosed: "This request has already been answered or cancelled"
        case .pendingRequest: "You already have a swap request waiting"
        case .alreadyStarted: "This can't be changed after the Jam'iya starts"
        case .tooFewPlaces(let minimum): "It needs at least \(minimum) members (everyone already in it)"
        case .notInvited: "This person has already answered the invitation"
        case .turnChangeClosed: "Turns can't be changed directly any more. Ask another member to swap"
        case .chooseTurnFirst: "Choose a turn first, then you can ask to swap"
        case .swapConflict: "This member has already asked to swap with you. Open their request instead"
        case .proofNeeded: "Add the reference number and a screenshot"
        case .paymentWaiting: "A payment for this is already waiting for an answer"
        case .joinFirst: "Join this Jam'iya first, then you can add people"
        case .payOwnFirst: "Pay your own share first, then you can cover others"
        case .detailsLocked: "The details can't change once someone else is invited or in"
        case .closed: "This Jam'iya has closed, so nobody new can join"
        case .invalidName: "Use 1 to 30 characters for the Jam'iya name"
        case .debtBlocksEarlierTurn: "Someone who still owes money can't move to an earlier turn"
        }
    }
}

@MainActor
struct JamiyaService {
    let store: DataStore
    let me: AppUser

    // MARK: - Reading

    private func path(_ id: String) -> String { "\(FirestorePath.jamiyas)/\(id)" }
    private func swapPath(_ jamiyaId: String, _ requestId: String) -> String {
        "\(FirestorePath.swapRequests(of: jamiyaId))/\(requestId)"
    }

    func latest(_ id: String) async throws -> Jamiya {
        guard let jamiya = try await store.get(Jamiya.self, at: path(id)) else { throw JamiyaError.notFound }
        return jamiya
    }

    /// Edits one Jam'iya as a transaction (see the note at the top). `edit` may run more
    /// than once, so it only changes the value; notifications are sent afterwards.
    @discardableResult
    func change(_ id: String, _ edit: @escaping @Sendable (inout Jamiya) throws -> Void) async throws -> Jamiya {
        do {
            return try await store.update(Jamiya.self, at: path(id), edit)
        } catch DataStoreError.notFound {
            throw JamiyaError.notFound
        }
    }

    /// Same for a swap request.
    @discardableResult
    private func changeSwap(_ request: SwapRequest, in jamiyaId: String,
                            _ edit: @escaping @Sendable (inout SwapRequest) throws -> Void) async throws -> SwapRequest {
        do {
            return try await store.update(SwapRequest.self, at: swapPath(jamiyaId, request.id), edit)
        } catch DataStoreError.notFound {
            throw JamiyaError.requestClosed
        }
    }

    /// Live copy of one Jam'iya I'm in. Sends nil if I'm no longer a member.
    func watch(_ id: String) -> AsyncThrowingStream<Jamiya?, Error> {
        let store = store
        let myId = me.id
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await items in store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                                        whereArray: "memberIds", contains: myId) {
                        continuation.yield(items.first { $0.id == id })
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Live list of swap requests in one Jam'iya, newest first.
    func watchSwaps(_ jamiyaId: String) -> AsyncThrowingStream<[SwapRequest], Error> {
        let store = store
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await items in store.listen(SwapRequest.self, in: FirestorePath.swapRequests(of: jamiyaId)) {
                        continuation.yield(items.sorted { $0.createdAt > $1.createdAt })
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Notifications

    /// Sends through the team's shared NotificationService (task F7). A failed
    /// notification never undoes the change itself, so errors are only reported back (false).
    @discardableResult
    func notify(_ userIds: [String], kind: AppNotification.Kind, title: String, body: String,
                        jamiya: Jamiya, referenceId: String? = nil, includingMe: Bool = false,
                        event: JamiyaEvent? = nil) async -> Bool {
        let others = includingMe ? userIds : userIds.filter { $0 != me.id }
        guard !others.isEmpty else { return true }
        do {
            try await NotificationService(store: store)
                .send(to: others, kind: kind, module: .jamiya, title: title, body: body,
                      groupId: jamiya.id, referenceId: referenceId, from: me.id, event: event)
            return true
        } catch {
            return false
        }
    }

    // MARK: - J2 · Create

    func create(name: String, description: String, memberCount: Int, monthly: Money,
                startDate: Date) async throws -> Jamiya {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= JamiyaRules.nameLimit else { throw JamiyaError.invalidName }
        try await PauseCheck.ensureAllowed(.jamiya, .create, me: me, store: store)
        let jamiya = Jamiya(id: store.newId(), name: name, description: description, hostId: me.id,
                            memberIds: [me.id], memberCount: memberCount, monthlyContribution: monthly,
                            joinCode: Self.makeJoinCode(), startDate: startDate,
                            rulesAccepted: [me.id: .now])
        try await store.create(jamiya, at: path(jamiya.id))
        let lookup = JoinCode(id: Self.normalised(jamiya.joinCode), module: .jamiya,
                              groupId: jamiya.id, hostId: me.id)
        try await store.set(lookup, at: FirestorePath.joinCode(lookup.id))
        return jamiya
    }

    /// e.g. "J-7K2Q9": J for Jam'iya (Lammah uses L, Qattah Q), then 5 letters and numbers.
    /// Letters and digits that look alike (O/0, I/1) are left out.
    static func makeJoinCode() -> String {
        let pool = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let suffix = String((0..<5).map { _ in pool.randomElement() ?? "X" })
        return "J-\(suffix)"
    }

    // MARK: - J3 · Invite

    /// Anyone who has joined can add people, until it starts. They're invited: they still
    /// accept or decline themselves. (The Firestore rules check the same things.)
    func invite(_ userIds: [String], to jamiyaId: String) async throws {
        let myId = me.id
        if try await latest(jamiyaId).hostId != myId {
            guard !me.isLimited else { throw AccountLimitError.restricted }
            try await PauseCheck.ensureAllowed(.jamiya, .join, me: me, store: store)
        }
        try await GroupReview.ensureOpen(jamiyaId, store: store)
        let added = Captured<[String]>([])
        let jamiya = try await change(jamiyaId) { jamiya in
            guard jamiya.joinedIds.contains(myId) else { throw JamiyaError.joinFirst }
            guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
            var seen = Set(jamiya.memberIds) // never the same person twice
            let newIds = userIds.filter { seen.insert($0).inserted }
            guard jamiya.memberIds.count + newIds.count <= jamiya.memberCount else { throw JamiyaError.full }
            jamiya.memberIds += newIds
            jamiya.invitedIds = jamiya.invited + newIds
            added.value = newIds
        }
        await notify(added.value, kind: .invitation, title: "\(me.fullName) invited you to \(jamiya.name)",
                     body: "\(jamiya.monthlyContribution.formatted()) a month · \(jamiya.memberCount) members",
                     jamiya: jamiya)
    }

    /// Result of reminding an invited member.
    enum ReminderResult: Equatable {
        case sent
        /// Reminded less than 30 minutes ago (by this or another device of the host).
        case tooSoon(lastSentAt: Date)
    }

    /// Host reminds one invited member. The reminder stamp (server time) and the
    /// notification are saved together; the rules refuse both within 30 minutes of the
    /// last one, so the limit holds even for a modified app.
    func remindInvitation(_ userId: String, in jamiyaId: String) async throws -> ReminderResult {
        let jamiya = try await latest(jamiyaId)
        guard jamiya.hostId == me.id else { throw JamiyaError.notHost }
        guard jamiya.status == .waiting, jamiya.invited.contains(userId) else { throw JamiyaError.notInvited }
        let stampPath = FirestorePath.inviteReminder(jamiyaId, userId)
        if let last = try? await store.get(InviteReminder.self, at: stampPath),
           ReminderCooldown.remaining(lastSentAt: last.lastSentAt) != nil {
            return .tooSoon(lastSentAt: last.lastSentAt)
        }
        // No amounts in the text: it can show on a locked screen.
        let note = AppNotification(id: store.newId(), kind: .invitationReminder, module: .jamiya,
                                   title: "\(me.fullName) is waiting for you to join \(jamiya.name)",
                                   body: "Open the invitation to accept or decline.",
                                   groupId: jamiyaId, fromUserId: me.id)
        let stamp = InviteReminder(id: userId, lastSentAt: .now, sentBy: me.id)
        do {
            try await store.writeTogether([
                BatchWrite(path: stampPath, value: stamp, serverTimeFields: ["lastSentAt"]),
                BatchWrite(path: NotificationService.path(userId, note.id), value: note),
            ])
        } catch let error as NSError where error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
            // The server says too soon (another device, or this phone's clock is off).
            if let last = try? await store.get(InviteReminder.self, at: stampPath),
               ReminderCooldown.remaining(lastSentAt: last.lastSentAt) != nil {
                return .tooSoon(lastSentAt: last.lastSentAt)
            }
            throw error
        }
        return .sent
    }

    func approve(_ request: JoinRequest) async throws {
        let myId = me.id
        let jamiya = try await change(request.groupId) { jamiya in
            guard jamiya.hostId == myId else { throw JamiyaError.notHost }
            guard !jamiya.memberIds.contains(request.requesterId) else { return }
            guard !jamiya.isFull else { throw JamiyaError.full }
            jamiya.memberIds.append(request.requesterId)
        }
        var updated = request
        updated.status = .approved
        try await store.set(updated, at: "\(FirestorePath.joinRequests)/\(request.id)")
        await notify([request.requesterId], kind: .requestApproved,
                     title: "\(me.fullName) accepted your request",
                     body: "You are now a member of \(jamiya.name). Choose your turn.", jamiya: jamiya)
    }

    func decline(_ request: JoinRequest) async throws {
        var updated = request
        updated.status = .declined
        try await store.set(updated, at: "\(FirestorePath.joinRequests)/\(request.id)")
        let jamiya = try await latest(request.groupId)
        await notify([request.requesterId], kind: .requestDeclined,
                     title: "Your request to join \(jamiya.name) was declined",
                     body: "You can ask \(me.firstName) for another code.", jamiya: jamiya)
    }

    /// Join requests waiting for my answer. Found through my notifications, because
    /// the security rules only let me read requests that name me as host.
    func pendingRequests(for jamiyaId: String, notes: [AppNotification]) async -> [JoinRequest] {
        let ids = Set(notes.filter { $0.kind == .joinRequest && $0.groupId == jamiyaId }.compactMap(\.referenceId))
        var found: [JoinRequest] = []
        for id in ids {
            if let request = try? await store.get(JoinRequest.self, at: "\(FirestorePath.joinRequests)/\(id)"),
               request.status == .pending {
                found.append(request)
            }
        }
        return found.sorted { $0.createdAt < $1.createdAt }
    }

    // MARK: - J3 · Host edits before the start

    /// The host can change any detail while nobody else is invited or in. After that only the start date,
    /// once that day is over and the Jam'iya didn't start.
    func updateDetails(_ jamiyaId: String, name: String, description: String,
                       memberCount: Int, monthly: Money, startDate: Date) async throws {
        let myId = me.id
        let before = Captured<Date?>(nil)
        let jamiya = try await change(jamiyaId) { jamiya in
            guard jamiya.hostId == myId else { throw JamiyaError.notHost }
            guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
            before.value = jamiya.startDate
            guard jamiya.canEditDetails else {
                guard jamiya.canMoveStartDate(), jamiya.name == name, jamiya.description == description,
                      jamiya.memberCount == memberCount, jamiya.monthlyContribution == monthly else { throw JamiyaError.detailsLocked }
                jamiya.startDate = startDate
                return
            }
            guard memberCount >= jamiya.minimumMemberCount else { throw JamiyaError.tooFewPlaces(jamiya.minimumMemberCount) }
            // Fewer places: my own turn is cleared if it no longer exists, so I pick again.
            jamiya.turns = jamiya.turns.filter { $0.value <= memberCount }
            jamiya.startDate = startDate
            if jamiya.name != name {
                guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      name.count <= JamiyaRules.nameLimit else { throw JamiyaError.invalidName }
            }
            jamiya.name = name
            jamiya.description = description
            jamiya.memberCount = memberCount
            jamiya.monthlyContribution = monthly
        }
        guard before.value != startDate else { return }
        await notify(jamiya.memberIds, kind: .general, title: "\(jamiya.name) has a new start date",
                     body: "It now starts \(startDate.benahDay).", jamiya: jamiya, event: .startDateChanged)
    }

    /// Host removes someone (joined or invited) before the start.
    func removeMember(_ userId: String, from jamiyaId: String) async throws {
        let myId = me.id
        // Told first, while they're still in it (the rules only allow notifications in a group).
        let before = try await latest(jamiyaId)
        guard before.hostId == myId, userId != myId else { throw JamiyaError.notHost }
        guard before.status == .waiting else { throw JamiyaError.alreadyStarted }
        await notify([userId], kind: .general, title: "You were removed from \(before.name)",
                     body: "\(me.fullName) removed you before it started.", jamiya: before, event: .removed)
        _ = try await change(jamiyaId) { jamiya in
            guard jamiya.hostId == myId, userId != myId else { throw JamiyaError.notHost }
            guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
            jamiya.memberIds.removeAll { $0 == userId }
            jamiya.invitedIds = jamiya.invited.filter { $0 != userId }
            jamiya.turns[userId] = nil
        }
    }

    /// Host deletes the Jam'iya before it starts. Everyone else is told it was cancelled.
    func delete(_ jamiyaId: String) async throws {
        let jamiya = try await latest(jamiyaId)
        guard jamiya.hostId == me.id else { throw JamiyaError.notHost }
        guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
        try await GroupHold.ensureCanDelete(jamiyaId, store: store)   // open report (30 Dec, Sarah)
        await notify(jamiya.memberIds, kind: .general, title: "\(me.fullName) cancelled \(jamiya.name)",
                     body: "The Jam'iya with a monthly contribution of \(jamiya.monthlyContribution.formatted()) was cancelled. Contact \(me.firstName) for details.",
                     jamiya: jamiya, event: .cancelled)
        try await store.delete(at: path(jamiyaId))
        try? await store.delete(at: FirestorePath.joinCode(Self.normalised(jamiya.joinCode)))
    }

    // MARK: - J3 · Invitations (invited member)

    /// Told to the host once, with the news that the last person joined.
    private static let newDateNeeded = "Everyone's in, but the start date has passed. Pick a new one so it can start."

    func acceptInvitation(_ jamiyaId: String) async throws {
        guard !me.isLimited else { throw AccountLimitError.restricted }
        try await GroupReview.ensureOpen(jamiyaId, store: store)
        try await PauseCheck.ensureAllowed(.jamiya, .join, me: me, store: store)
        let myId = me.id
        let jamiya = try await change(jamiyaId) { jamiya in
            guard jamiya.status != .completed else { throw JamiyaError.closed }
            jamiya.invitedIds = jamiya.invited.filter { $0 != myId }
            jamiya.acceptRules(as: myId)
        }
        await notify([jamiya.hostId], kind: .general, title: "\(me.fullName) joined \(jamiya.name)",
                     body: jamiya.needsNewStartDate ? Self.newDateNeeded
                        : "\(jamiya.joinedIds.count) of \(jamiya.memberCount) members have joined.", jamiya: jamiya,
                     event: .memberJoined)
    }

    func declineInvitation(_ jamiyaId: String) async throws {
        let myId = me.id
        // Told first, while I'm still in it (the rules only allow notifications in a group).
        let before = try await latest(jamiyaId)
        await notify([before.hostId], kind: .invitationDeclined,
                     title: "\(me.fullName) declined your invitation", body: before.name, jamiya: before,
                     event: .invitationDeclined)
        _ = try await change(jamiyaId) { jamiya in
            jamiya.invitedIds = jamiya.invited.filter { $0 != myId }
            jamiya.memberIds.removeAll { $0 == myId }
            jamiya.turns[myId] = nil
        }
    }

    // MARK: - J5 · Join with a code

    func find(code: String) async throws -> Jamiya? {
        let wanted = Self.normalised(code)
        guard !wanted.isEmpty,
              let lookup = try await store.get(JoinCode.self, at: FirestorePath.joinCode(wanted)),
              lookup.module == .jamiya else { return nil }
        // Rules let anyone with the code read a Jam'iya that is still waiting for members.
        return try await store.get(Jamiya.self, at: path(lookup.groupId))
    }

    static func normalised(_ code: String) -> String {
        code.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Join straight away: sharing the code is the host's approval. The person only
    /// confirms (agrees to the terms) before this is called.
    func joinWithCode(_ jamiyaId: String) async throws {
        let myId = me.id
        guard !me.isLimited else { throw AccountLimitError.restricted }
        try await PauseCheck.ensureAllowed(.jamiya, .join, me: me, store: store)
        try await GroupReview.ensureOpen(jamiyaId, store: store)
        let jamiya = try await change(jamiyaId) { jamiya in
            guard !jamiya.memberIds.contains(myId) else { throw JamiyaError.alreadyMember }
            guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
            guard !jamiya.isFull else { throw JamiyaError.full }
            jamiya.memberIds.append(myId)
            jamiya.acceptRules(as: myId)
        }
        await notify([jamiya.hostId], kind: .general, title: "\(me.fullName) joined \(jamiya.name)",
                     body: jamiya.needsNewStartDate ? Self.newDateNeeded
                        : "They used your join code. \(jamiya.joinedIds.count) of \(jamiya.memberCount) members are in.",
                     jamiya: jamiya, event: .memberJoined)
    }

    // MARK: - J4 · Turns & start

    func chooseTurn(_ turn: Int, in jamiyaId: String) async throws {
        let myId = me.id
        do {
            try await change(jamiyaId) { jamiya in
                guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
                guard jamiya.allRounds.contains(turn) else { throw JamiyaError.turnTaken }
                if let owner = jamiya.recipient(ofRound: turn), owner != myId { throw JamiyaError.turnTaken }
                // Moving from one turn to another: only until the start day (Bahrain).
                // One transaction takes the new turn and releases the old one.
                if let current = jamiya.turns[myId], current != turn, !jamiya.allowsDirectTurnChange() {
                    throw JamiyaError.turnChangeClosed
                }
                jamiya.turns[myId] = turn
            }
        } catch let error as NSError where error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
            // Someone took the same turn a moment earlier: the rules refused the second
            // pick. Show the friendly message instead of "insufficient permissions".
            if let owner = try? await latest(jamiyaId).recipient(ofRound: turn), owner != myId {
                throw JamiyaError.turnTaken
            }
            throw error
        }
    }

    /// Starts the Jam'iya on its start date once everyone has joined. Anyone without a turn
    /// gets a free one at random. Runs from whichever member's app opens it first.
    func autoStartIfDue(_ jamiyaId: String) async {
        // Cheap check first, so members who open it on other days don't start a transaction.
        guard let current = try? await latest(jamiyaId), current.isDueToStart else { return }
        // If two members open it at the same moment, only the first start goes through:
        // the second sees it is already active and stops (no second "has started").
        guard let jamiya = try? await change(jamiyaId, { jamiya in
            guard jamiya.isDueToStart else { throw Skip() }
            var free = jamiya.freeTurns.shuffled()
            for uid in jamiya.memberIds where jamiya.turns[uid] == nil {
                guard let turn = free.popLast() else { break }
                jamiya.turns[uid] = turn
            }
            jamiya.status = .active
            jamiya.currentRound = 1
            jamiya.ledgerStart = 1
            jamiya.paidThisRound = [:]
        }) else { return }
        // Whoever receives round 1 doesn't pay it, so they get their own text.
        let receiver = jamiya.recipient(ofRound: 1)
        let payers = jamiya.memberIds.filter { $0 != receiver }
        let notifications = NotificationService(store: store)
        if !payers.isEmpty {
            try? await notifications
                .send(to: payers, kind: .general, module: .jamiya, title: "\(jamiya.name) has started",
                      body: "Pay \(jamiya.monthlyContribution.formatted()) today. Payments and payouts are on the same day every month.",
                      groupId: jamiya.id, event: .started)
        }
        if let receiver {
            try? await notifications
                .send(to: [receiver], kind: .general, module: .jamiya, title: "\(jamiya.name) has started",
                      body: "You receive round 1, so you don't pay this month. Payments and payouts are on the same day every month.",
                      groupId: jamiya.id, event: .started)
        }
    }

    // MARK: - J6 · Leave before start

    func leave(_ jamiyaId: String) async throws {
        let myId = me.id
        // Told first, while I'm still in it (the rules only allow notifications in a group).
        let before = try await latest(jamiyaId)
        guard before.status == .waiting, before.hostId != myId else { return }
        await notify([before.hostId], kind: .general, title: "\(me.fullName) left \(before.name)",
                     body: "Their place and turn are free again.", jamiya: before, event: .memberLeft)
        do {
            _ = try await change(jamiyaId) { jamiya in
                guard jamiya.status == .waiting, jamiya.hostId != myId else { throw Skip() }
                jamiya.memberIds.removeAll { $0 == myId }
                jamiya.invitedIds = jamiya.invited.filter { $0 != myId }
                jamiya.turns[myId] = nil
            }
        } catch is Skip {
            return
        }
    }

    // MARK: - J7 · Active round

    struct RemindResult: Equatable, Sendable {
        /// Who was really reminded.
        var reminded: [String] = []
        /// Somebody wasn't, because they had one less than an hour ago.
        var tooSoon = false
    }

    /// "Remind" for payments and debts, from any button: each member once an hour at most, whoever
    /// sends it (JamiyaRemindLimit). A share that became a debt gets the debt reminder.
    @discardableResult
    func remindToPay(_ shares: [JamiyaShare], in jamiya: Jamiya) async -> RemindResult {
        var result = RemindResult()
        guard Connectivity.shared.isOnline else { return result }
        let limit = JamiyaRemindLimit.shared
        // Marked on this phone first, so a second fast tap finds nobody left.
        let allowed = Set(limit.claim(shares.map(\.memberId), in: jamiya.id, by: me.id))
        result.tooSoon = shares.contains { !allowed.contains($0.memberId) }
        var done: Set<String> = [], isShared = true
        for share in shares where allowed.contains(share.memberId) && done.insert(share.memberId).inserted {
            switch await remindOnce(share, in: jamiya, isShared: &isShared) {
            case .sent: result.reminded.append(share.memberId)
            case .tooSoon:
                result.tooSoon = true
                limit.release(share.memberId, in: jamiya.id, by: me.id)
            case .failed: limit.release(share.memberId, in: jamiya.id, by: me.id)
            }
        }
        return result
    }

    private enum RemindOutcome { case sent, tooSoon, failed }

    /// The shared time and the notification are saved together, so of two people reminding the
    /// same member at once only one gets through.
    /// `isShared` turns false when the server's rules don't know the shared times yet: then, as
    /// before them, the host and whoever is owed a debt remind with this phone's own limit.
    private func remindOnce(_ share: JamiyaShare, in jamiya: Jamiya, isShared: inout Bool) async -> RemindOutcome {
        guard isShared else { return await remindUnshared(share, in: jamiya) }
        let limit = JamiyaRemindLimit.shared
        let member = share.memberId
        // Owed because I covered them: the rules want to see which payment that was.
        let cover = share.coveredBy == me.id ? share.cover?.id : nil
        let stamp = PaymentReminder(id: member, lastSentAt: .now, sentBy: me.id, round: share.round, coverId: cover)
        let note = AppNotification.reminder(share.isDebt ? await debtReminder(share, in: jamiya) : paymentReminder(in: jamiya),
                                            id: store.newId(), in: jamiya, from: me.id)
        let path = FirestorePath.paymentReminder(jamiya.id, member)

        // Refused can also mean that the group was being saved at that moment (see
        // NotificationService.create), so it's tried again shortly after.
        for delay in [0.3, 1.0, nil] {
            do {
                try await store.writeTogether([
                    BatchWrite(path: path, value: stamp, serverTimeFields: ["lastSentAt"]),
                    BatchWrite(path: NotificationService.path(member, note.id), value: note),
                ])
                limit.note(stamp, of: member, in: jamiya.id, for: me.id)
                return .sent
            } catch let error as NSError where error.isPermissionDenied {
                switch await sharedReminder(of: member, in: jamiya.id) {
                case .last(let last):
                    limit.note(last, of: member, in: jamiya.id, for: me.id)
                    if let last, last.lastSentAt.addingTimeInterval(JamiyaRemindTimes.gap) > .now { return .tooSoon }
                case .hidden: return .tooSoon
                case .unknown: break
                case .notLive:
                    if delay == 0.3 { break } // asked twice before believing it
                    isShared = false
                    limit.setShared(nil, in: jamiya.id, for: me.id)
                    return await remindUnshared(share, in: jamiya)
                }
                guard let delay else { return .failed }
                try? await Task.sleep(for: .seconds(delay))
            } catch {
                return .failed
            }
        }
        return .failed
    }

    private func remindUnshared(_ share: JamiyaShare, in jamiya: Jamiya) async -> RemindOutcome {
        guard jamiya.isHost(me.id) || share.isDebt && share.creditorId == me.id else { return .failed }
        return await (share.isDebt ? remindDebt(share, in: jamiya) : remind([share.memberId], in: jamiya)) ? .sent : .failed
    }

    private enum SharedReminder {
        /// The last one, nil when there was none.
        case last(PaymentReminder?)
        /// Somebody else sent it, and only the host and the receivers may see when.
        case hidden
        /// The rules on the server don't have the shared times yet.
        case notLive
        case unknown
    }

    private func sharedReminder(of member: String, in jamiyaId: String) async -> SharedReminder {
        do {
            return .last(try await store.get(PaymentReminder.self, at: FirestorePath.paymentReminder(jamiyaId, member)))
        } catch let error as NSError where error.isPermissionDenied {
            // Any member may find that a time doesn't exist, once the rules know them.
            do {
                _ = try await store.get(PaymentReminder.self, at: FirestorePath.paymentReminder(jamiyaId, "none"))
                return .hidden
            } catch let error as NSError where error.isPermissionDenied {
                return .notLive
            } catch { return .unknown }
        } catch { return .unknown }
    }

    private func paymentReminder(in jamiya: Jamiya) -> ReminderText {
        let due = jamiya.dueDate(ofRound: jamiya.currentRound)
        return ReminderText(title: "Reminder: your \(jamiya.name) payment is unpaid",
                            body: "Your \(jamiya.monthlyContribution.formatted()) contribution for round \(jamiya.currentRound) \(due < .now ? "was" : "is") due \(due.benahDay).",
                            event: .paymentReminder)
    }

    /// False if it couldn't be sent.
    @discardableResult
    func remind(_ userIds: [String], in jamiya: Jamiya) async -> Bool {
        let text = paymentReminder(in: jamiya)
        return await notify(userIds, kind: .reminder, title: text.title, body: text.body, jamiya: jamiya, event: text.event)
    }

    /// Automatic notices, sent once per round by whichever member's app opens the Jam'iya first:
    ///  • the day before the due day → "due tomorrow" to everyone who hasn't paid
    ///    (on the day itself, "round 2 has started" already asks them to pay)
    ///  • once the whole due day has passed → "X's payment is late" to the rest
    /// Then the late and debt notices (see sendPaymentNotices).
    /// (A real app would do this on a server at a fixed time; this keeps it simple.)
    func sendAutomaticNotices(_ jamiyaId: String) async {
        guard let current = try? await latest(jamiyaId) else { return }
        await sendPaymentNotices(current)
        let round = current.currentRound
        let due = current.noticeDue()
        guard due == .missed || due == .dueTomorrow, current.joinedIds.contains(where: { current.needsToPay($0) }) else { return }
        // Claim this round's notice in a transaction: if two members open the Jam'iya at
        // the same moment, only one of them sends it.
        guard let jamiya = try? await change(jamiyaId, { jamiya in
            guard jamiya.status == .active, jamiya.currentRound == round else { throw Skip() }
            switch due {
            case .missed:
                guard jamiya.lateNoticeRound != round else { throw Skip() }
                jamiya.lateNoticeRound = round
                jamiya.remindedRound = round
            case .dueTomorrow:
                guard jamiya.remindedRound != round else { throw Skip() }
                jamiya.remindedRound = round
            case .dueToday, .none:
                throw Skip()
            }
        }) else { return }

        let unpaid = jamiya.joinedIds.filter { jamiya.needsToPay($0) }
        guard !unpaid.isEmpty else { return }
        let amount = jamiya.monthlyContribution.formatted()
        let dueDate = jamiya.dueDate(ofRound: round)
        if due == .missed {
            // The late member gets "Your payment is late" from sendPaymentNotices.
            for missed in unpaid {
                let others = jamiya.joinedIds.filter { $0 != missed }
                let missedName = await name(of: missed)
                await notifyAll(others, kind: .general,
                                title: "\(missedName)'s payment is late",
                                body: "\(jamiya.name) · round \(round)", jamiya: jamiya)
            }
        } else {
            await notifyAll(unpaid, kind: .paymentDue,
                            title: "\(jamiya.name): payment due tomorrow",
                            body: "Your \(amount) for round \(round) is due \(dueDate.benahDay).", jamiya: jamiya)
        }
    }

    /// Like `notify`, but includes me (automatic notices go to everyone concerned).
    private func notifyAll(_ userIds: [String], kind: AppNotification.Kind, title: String, body: String,
                           jamiya: Jamiya) async {
        guard !userIds.isEmpty else { return }
        try? await NotificationService(store: store)
            .send(to: userIds, kind: kind, module: .jamiya, title: title, body: body, groupId: jamiya.id)
    }

    func name(of userId: String) async -> String {
        (try? await store.get(AppUser.self, at: FirestorePath.user(userId)))?.fullName ?? "A member"
    }

    // MARK: - J8 · Direct swap

    func requestDirectSwap(in jamiya: Jamiya, with userId: String, message: String,
                           existing: [SwapRequest]) async throws {
        _ = try await sendDirectSwap(jamiyaId: jamiya.id, to: userId, message: message)
    }

    /// Before the start (or during the rotation): ask the member who holds `turn` to swap.
    @discardableResult
    func requestTurnSwap(_ turn: Int, in jamiyaId: String, message: String = "") async throws -> SwapRequest {
        let jamiya = try await latest(jamiyaId)
        guard jamiya.turns[me.id] != nil else { throw JamiyaError.chooseTurnFirst }
        guard let owner = jamiya.recipient(ofRound: turn), owner != me.id else { throw JamiyaError.swapNotPossible }
        return try await sendDirectSwap(jamiyaId: jamiyaId, to: owner, message: message)
    }

    /// Without a turn yet: ask `owner` for their month. If they agree, it's mine and they pick a
    /// free one (`giveTurn`). Nothing changes until then.
    @discardableResult
    func askForTurn(_ turn: Int, of owner: String, in jamiyaId: String, message: String = "") async throws -> SwapRequest {
        let jamiya = try await latest(jamiyaId)
        let request = SwapRequest(id: store.newId(), fromUserId: me.id, toUserIds: [owner], kind: .direct,
                                  message: message.isEmpty ? nil : message, toRound: turn)
        guard owner != me.id, request.isStillValid(in: jamiya) else { throw JamiyaError.swapNotPossible }
        let existing = try await store.list(SwapRequest.self, in: FirestorePath.swapRequests(of: jamiyaId))
        if let conflict = Self.swapConflict(existing, from: me.id, to: owner, in: jamiya) { throw conflict }
        try await store.create(request, at: swapPath(jamiyaId, request.id))
        await notify([owner], kind: .swapRequest, title: "\(me.fullName) asks for your turn",
                     body: "\(jamiya.name) · \(jamiya.roundText(turn)). If you agree, you pick another free month.",
                     jamiya: jamiya, referenceId: request.id)
        return request
    }

    /// Agrees to `askForTurn`: my month goes to them and I take the free month `newTurn`. One
    /// transaction with the request, so nobody is ever left without a turn or with two.
    func giveTurn(for request: SwapRequest, taking newTurn: Int, in jamiyaId: String) async throws -> Jamiya {
        let myId = me.id
        guard request.toUserIds == [myId] else { throw JamiyaError.swapNotPossible }
        let given = Captured(0)
        let jamiya: Jamiya
        do {
            jamiya = try await store.updateTogether(Jamiya.self, at: path(jamiyaId),
                                                    SwapRequest.self, at: swapPath(jamiyaId, request.id)) { jamiya, ask in
                guard ask.status == .pending else { throw JamiyaError.requestClosed }
                guard ask.asksForTurn, ask.toUserIds == [myId], ask.isStillValid(in: jamiya),
                      let mine = jamiya.turns[myId] else { throw JamiyaError.swapNotPossible }
                guard jamiya.freeTurns.contains(newTurn) else { throw JamiyaError.turnTaken }
                jamiya.turns[ask.fromUserId] = mine
                jamiya.turns[myId] = newTurn
                jamiya.turnRequest = ask.id
                ask.status = .accepted
                ask.acceptedBy = myId
                given.value = mine
            }
        } catch DataStoreError.notFound {
            throw JamiyaError.requestClosed
        } catch JamiyaError.swapNotPossible {
            try? await invalidate(request, in: jamiyaId)
            throw JamiyaError.swapNotPossible
        }
        let asker = request.fromUserId
        await notify([asker], kind: .swapAccepted, title: "\(me.fullName) gave you their turn",
                     body: "Your turn is now \(jamiya.roundText(given.value)).", jamiya: jamiya)
        if ![asker, myId].contains(jamiya.hostId) {
            await notify([jamiya.hostId], kind: .swapAccepted,
                         title: "\(me.fullName) gave \(await name(of: asker)) round \(given.value) and took round \(newTurn)",
                         body: jamiya.name, jamiya: jamiya, event: .turnsChanged)
        }
        await invalidateOutdated(in: jamiya)
        return jamiya
    }

    /// Which existing request blocks a new one from `from` to `to`, if any. Only requests
    /// that are still valid count (one whose turns changed no longer blocks anything).
    nonisolated static func swapConflict(_ existing: [SwapRequest], from: String, to: String, in jamiya: Jamiya) -> JamiyaError? {
        let live = existing.filter { $0.isStillValid(in: jamiya) }
        if live.contains(where: { $0.fromUserId == from }) { return .pendingRequest }
        // Their request to me blocks a new one only while I haven't answered it
        // (a group request I already declined or accepted stays open for others).
        if live.contains(where: { $0.fromUserId == to && $0.toUserIds.contains(from) && !$0.hasAnswered(from) }) {
            return .swapConflict
        }
        return nil
    }

    private func sendDirectSwap(jamiyaId: String, to userId: String, message: String) async throws -> SwapRequest {
        let jamiya = try await latest(jamiyaId)
        guard let mine = jamiya.turns[me.id] else { throw JamiyaError.chooseTurnFirst }
        guard let theirs = jamiya.turns[userId], userId != me.id,
              jamiya.canSwap(round: mine), jamiya.canSwap(round: theirs) else { throw JamiyaError.swapNotPossible }
        // Whoever would get the earlier turn can't have a debt.
        guard !jamiya.hasDebt(theirs < mine ? me.id : userId) else { throw JamiyaError.debtBlocksEarlierTurn }
        // Fresh list (not what the screen had): no duplicate or opposite request.
        let existing = try await store.list(SwapRequest.self, in: FirestorePath.swapRequests(of: jamiyaId))
        if let conflict = Self.swapConflict(existing, from: me.id, to: userId, in: jamiya) { throw conflict }
        let request = SwapRequest(id: store.newId(), fromUserId: me.id, toUserIds: [userId], kind: .direct,
                                  message: message.isEmpty ? nil : message, fromRound: mine, toRound: theirs)
        try await store.create(request, at: swapPath(jamiya.id, request.id))
        await notify([userId], kind: .swapRequest, title: "\(me.fullName) asked to swap turns",
                     body: "\(jamiya.name) · their \(jamiya.roundText(mine)) for your \(jamiya.roundText(theirs))",
                     jamiya: jamiya, referenceId: request.id)
        return request
    }

    // MARK: - J9 · Group swap

    func requestGroupSwap(in jamiya: Jamiya, wantsLater: Bool, message: String,
                          existing: [SwapRequest]) async throws {
        let fresh = (try? await store.list(SwapRequest.self, in: FirestorePath.swapRequests(of: jamiya.id))) ?? existing
        guard !fresh.contains(where: { $0.fromUserId == me.id && $0.isStillValid(in: jamiya) }) else {
            throw JamiyaError.pendingRequest
        }
        guard let mine = jamiya.turns[me.id], jamiya.canSwap(round: mine) else { throw JamiyaError.swapNotPossible }
        if !wantsLater, jamiya.hasDebt(me.id) { throw JamiyaError.debtBlocksEarlierTurn }
        let targets = jamiya.swapCandidates(for: me.id, later: wantsLater)
        guard !targets.isEmpty else { throw JamiyaError.swapNotPossible }
        let request = SwapRequest(id: store.newId(), fromUserId: me.id, toUserIds: targets, kind: .group,
                                  message: message, fromRound: mine, wantsLater: wantsLater,
                                  acceptedIds: [], declinedIds: [])
        try await store.create(request, at: swapPath(jamiya.id, request.id))
        await notify(targets, kind: .swapRequest,
                     title: "\(me.fullName) would like \(wantsLater ? "a later" : "an earlier") turn",
                     body: "\(jamiya.name) · they have \(jamiya.roundText(mine))", jamiya: jamiya, referenceId: request.id)
    }

    /// Group request: the asker picks one of the members who accepted.
    func completeGroupSwap(_ request: SwapRequest, with userId: String, in jamiyaId: String) async throws {
        guard request.status == .pending, request.fromUserId == me.id else { throw JamiyaError.requestClosed }
        let jamiya = try await swapTurns(me.id, userId, in: jamiyaId, expectedRound: request.fromRound)
        try await changeSwap(request, in: jamiyaId) { updated in
            updated.status = .accepted
            updated.acceptedBy = userId
        }
        await notify([userId], kind: .swapAccepted, title: "You swapped turns with \(me.fullName)",
                     body: "Your turn is now \(jamiya.roundText(jamiya.turns[userId] ?? 0)).", jamiya: jamiya)
        await tellHostAboutSwap(me.id, userId, in: jamiya)
        let others = (request.acceptedIds ?? []).filter { $0 != userId }
        await notify(others, kind: .general, title: "\(me.firstName) swapped with someone else",
                     body: "Your turn stays the same. Thanks for offering.", jamiya: jamiya)
    }

    // MARK: - Answering a swap (both kinds)

    func respond(to request: SwapRequest, accept: Bool, in jamiyaId: String) async throws {
        let myId = me.id
        guard let current = try await store.get(SwapRequest.self, at: swapPath(jamiyaId, request.id)),
              current.status == .pending else { throw JamiyaError.requestClosed }

        if current.kind == .direct {
            if accept {
                // Agreeing to give my month needs a new one: see `giveTurn`.
                guard !current.asksForTurn else { throw JamiyaError.swapNotPossible }
                let jamiya: Jamiya
                do {
                    // Re-checks inside the transaction: both members still hold the turns
                    // the request was made for, and both can still be swapped.
                    jamiya = try await swapTurns(current.fromUserId, myId, in: jamiyaId,
                                                 expectedRound: current.fromRound, expectedOther: current.toRound)
                } catch JamiyaError.swapNotPossible {
                    try? await invalidate(current, in: jamiyaId)
                    throw JamiyaError.swapNotPossible
                }
                try await changeSwap(current, in: jamiyaId) { updated in
                    guard updated.status == .pending else { throw JamiyaError.requestClosed }
                    updated.status = .accepted
                    updated.acceptedBy = myId
                }
                await notify([current.fromUserId], kind: .swapAccepted, title: "\(me.fullName) accepted your swap",
                             body: "Your turn is now \(jamiya.roundText(jamiya.turns[current.fromUserId] ?? 0)).",
                             jamiya: jamiya)
                await tellHostAboutSwap(current.fromUserId, myId, in: jamiya)
                await invalidateOutdated(in: jamiya)
            } else {
                try await changeSwap(current, in: jamiyaId) { updated in
                    guard updated.status == .pending else { throw JamiyaError.requestClosed }
                    updated.status = .declined
                }
                let jamiya = try await latest(jamiyaId)
                await notify([current.fromUserId], kind: .swapDeclined, title: "\(me.fullName) declined your \(current.asksForTurn ? "request" : "swap")",
                             body: current.asksForTurn ? "They keep their month. Pick a free one, or ask someone else." : "Your turn stays the same.",
                             jamiya: jamiya)
            }
        } else {
            // Several members may answer at once: each adds only themselves.
            try await changeSwap(current, in: jamiyaId) { updated in
                guard updated.status == .pending else { throw JamiyaError.requestClosed }
                if accept {
                    if !(updated.acceptedIds ?? []).contains(myId) { updated.acceptedIds = (updated.acceptedIds ?? []) + [myId] }
                } else {
                    if !(updated.declinedIds ?? []).contains(myId) { updated.declinedIds = (updated.declinedIds ?? []) + [myId] }
                }
            }
            if accept {
                let jamiya = try await latest(jamiyaId)
                await notify([current.fromUserId], kind: .swapAccepted,
                             title: "\(me.fullName) can swap with you",
                             body: "Open \(jamiya.name) to choose who to swap with.", jamiya: jamiya)
            }
        }
    }

    /// The order changed: the host hears about it too, unless they are one of the two.
    private func tellHostAboutSwap(_ a: String, _ b: String, in jamiya: Jamiya) async {
        guard ![a, b].contains(jamiya.hostId), let roundA = jamiya.turns[a], let roundB = jamiya.turns[b] else { return }
        await notify([jamiya.hostId], kind: .swapAccepted,
                     title: Self.swapNotice(await name(of: a), await name(of: b), rounds: [roundA, roundB]),
                     body: jamiya.name, jamiya: jamiya, event: .turnsChanged)
    }

    /// "Abbas and Noor swapped rounds 2 and 3" (full names when the first names are the same).
    nonisolated static func swapNotice(_ a: String, _ b: String, rounds: [Int]) -> String {
        func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }
        let same = first(a) == first(b)
        return "\(same ? a : first(a)) and \(same ? b : first(b)) swapped rounds \(rounds.sorted().map(String.init).joined(separator: " and "))"
    }

    func cancel(_ request: SwapRequest, in jamiyaId: String) async throws {
        guard request.fromUserId == me.id else { throw JamiyaError.requestClosed }
        try await changeSwap(request, in: jamiyaId) { updated in
            guard updated.status == .pending else { throw JamiyaError.requestClosed }
            updated.status = .cancelled
        }
        if let jamiya = try? await latest(jamiyaId) {
            let waiting = request.toUserIds.filter { !request.hasAnswered($0) || request.kind == .direct }
            await notify(waiting, kind: .swapCancelled, title: "\(me.fullName) cancelled their \(request.asksForTurn ? "request for your turn" : "swap request")",
                         body: "Your turn stays the same.", jamiya: jamiya, referenceId: request.id)
        }
    }

    /// Closes a request whose turns changed since it was sent (it can't be accepted).
    private func invalidate(_ request: SwapRequest, in jamiyaId: String) async throws {
        try await changeSwap(request, in: jamiyaId) { updated in
            guard updated.status == .pending else { throw JamiyaError.requestClosed }
            updated.status = .cancelled
            updated.invalidated = true
        }
    }

    /// After a swap: close every other pending request I'm part of that no longer matches
    /// the turns. (Requests between other members are closed by them, or shown as no
    /// longer valid, and can never be accepted.)
    private func invalidateOutdated(in jamiya: Jamiya) async {
        guard let all = try? await store.list(SwapRequest.self, in: FirestorePath.swapRequests(of: jamiya.id)) else { return }
        for request in all where request.status == .pending && !request.isStillValid(in: jamiya)
            && (request.fromUserId == me.id || request.toUserIds.contains(me.id)) {
            try? await invalidate(request, in: jamiya.id)
        }
    }

    /// Swaps two members' turns. Fails if a turn is already paid out or the asker's
    /// turn changed since they asked.
    private func swapTurns(_ a: String, _ b: String, in jamiyaId: String, expectedRound: Int?,
                           expectedOther: Int? = nil) async throws -> Jamiya {
        try await change(jamiyaId) { jamiya in
            guard let turnA = jamiya.turns[a], let turnB = jamiya.turns[b],
                  jamiya.canSwap(round: turnA), jamiya.canSwap(round: turnB) else { throw JamiyaError.swapNotPossible }
            if let expectedRound, expectedRound != turnA { throw JamiyaError.swapNotPossible }
            if let expectedOther, expectedOther != turnB { throw JamiyaError.swapNotPossible }
            guard !jamiya.hasDebt(turnB < turnA ? a : b) else { throw JamiyaError.debtBlocksEarlierTurn }
            jamiya.turns[a] = turnB
            jamiya.turns[b] = turnA
        }
    }
}

/// Thrown inside a transaction to stop without saving and without an error message.
struct Skip: Error {}

/// Lets a transaction's edit hand a value back out (the edit may run several times;
/// the last run wins, which is the one that was saved).
final class Captured<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}
