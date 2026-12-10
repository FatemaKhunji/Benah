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
//        J6 leave · J7 pay, remind, next round · J8 direct swap · J9 group swap

import Foundation

enum JamiyaError: LocalizedError {
    case notFound, turnTaken, full, alreadyMember, notHost, notReady, alreadyPaid
    case swapNotPossible, requestClosed, pendingRequest, alreadyStarted
    case tooFewPlaces(Int)

    var errorDescription: String? {
        switch self {
        case .notFound: "This Jam'iya couldn't be found"
        case .turnTaken: "That turn was just taken. Pick another"
        case .full: "This Jam'iya is full"
        case .alreadyMember: "You're already in this Jam'iya"
        case .notHost: "Only the host can do this"
        case .notReady: "Every member needs to join and choose a turn first"
        case .alreadyPaid: "You've already paid this round"
        case .swapNotPossible: "These turns can't be swapped any more"
        case .requestClosed: "This request has already been answered or cancelled"
        case .pendingRequest: "You already have a swap request waiting"
        case .alreadyStarted: "This can't be changed after the Jam'iya starts"
        case .tooFewPlaces(let minimum): "It needs at least \(minimum) members (people already in it or with a turn)"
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
    private func change(_ id: String, _ edit: @escaping @Sendable (inout Jamiya) throws -> Void) async throws -> Jamiya {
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
    /// notification never undoes the change itself, so errors are ignored here.
    private func notify(_ userIds: [String], kind: AppNotification.Kind, title: String, body: String,
                        jamiya: Jamiya, referenceId: String? = nil) async {
        let others = userIds.filter { $0 != me.id }
        guard !others.isEmpty else { return }
        try? await NotificationService(store: store)
            .send(to: others, kind: kind, module: .jamiya, title: title, body: body,
                  groupId: jamiya.id, referenceId: referenceId)
    }

    // MARK: - J2 · Create

    func create(name: String, description: String, memberCount: Int, monthly: Money,
                startDate: Date) async throws -> Jamiya {
        let jamiya = Jamiya(id: store.newId(), name: name, description: description, hostId: me.id,
                            memberIds: [me.id], memberCount: memberCount, monthlyContribution: monthly,
                            joinCode: Self.makeJoinCode(), startDate: startDate)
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

    // MARK: - J3 · Invite & join requests (host)

    func invite(_ userIds: [String], to jamiyaId: String) async throws {
        let added = Captured<[String]>([])
        let jamiya = try await change(jamiyaId) { jamiya in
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

    /// Host sends an invitation again to someone who hasn't answered.
    func remindInvitation(_ userId: String, in jamiya: Jamiya) async {
        await notify([userId], kind: .invitation, title: "\(me.fullName) is waiting for you to join \(jamiya.name)",
                     body: "\(jamiya.monthlyContribution.formatted()) a month · \(jamiya.memberCount) members",
                     jamiya: jamiya)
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

    /// The host can change any detail until the Jam'iya starts.
    func updateDetails(_ jamiyaId: String, name: String, description: String,
                       memberCount: Int, monthly: Money, startDate: Date) async throws {
        let myId = me.id
        let changedTerms = Captured(false)
        let jamiya = try await change(jamiyaId) { jamiya in
            guard jamiya.hostId == myId else { throw JamiyaError.notHost }
            guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
            guard memberCount >= jamiya.minimumMemberCount else { throw JamiyaError.tooFewPlaces(jamiya.minimumMemberCount) }
            changedTerms.value = jamiya.monthlyContribution != monthly || jamiya.memberCount != memberCount
                || jamiya.startDate != startDate
            jamiya.startDate = startDate
            jamiya.name = name
            jamiya.description = description
            jamiya.memberCount = memberCount
            jamiya.monthlyContribution = monthly
        }
        if changedTerms.value {
            await notify(jamiya.memberIds, kind: .general, title: "\(jamiya.name) was updated",
                         body: "Now \(monthly.formatted()) a month · \(memberCount) members · starts \(startDate.benahDay).",
                         jamiya: jamiya)
        }
    }

    /// Host removes someone (joined or invited) before the start.
    func removeMember(_ userId: String, from jamiyaId: String) async throws {
        let myId = me.id
        let jamiya = try await change(jamiyaId) { jamiya in
            guard jamiya.hostId == myId, userId != myId else { throw JamiyaError.notHost }
            guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
            jamiya.memberIds.removeAll { $0 == userId }
            jamiya.invitedIds = jamiya.invited.filter { $0 != userId }
            jamiya.turns[userId] = nil
        }
        await notify([userId], kind: .general, title: "You were removed from \(jamiya.name)",
                     body: "\(me.fullName) removed you before it started.", jamiya: jamiya)
    }

    /// Host deletes the Jam'iya before it starts. Everyone else is told it was cancelled.
    func delete(_ jamiyaId: String) async throws {
        let jamiya = try await latest(jamiyaId)
        guard jamiya.hostId == me.id else { throw JamiyaError.notHost }
        guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
        await notify(jamiya.memberIds, kind: .general, title: "\(me.fullName) cancelled \(jamiya.name)",
                     body: "The Jam'iya with a monthly contribution of \(jamiya.monthlyContribution.formatted()) was cancelled. Contact \(me.firstName) for details.",
                     jamiya: jamiya)
        try await store.delete(at: path(jamiyaId))
        try? await store.delete(at: FirestorePath.joinCode(Self.normalised(jamiya.joinCode)))
    }

    // MARK: - J3 · Invitations (invited member)

    func acceptInvitation(_ jamiyaId: String) async throws {
        let myId = me.id
        let jamiya = try await change(jamiyaId) { jamiya in
            jamiya.invitedIds = jamiya.invited.filter { $0 != myId }
        }
        await notify([jamiya.hostId], kind: .general, title: "\(me.fullName) joined \(jamiya.name)",
                     body: "\(jamiya.joinedIds.count) of \(jamiya.memberCount) members have joined.", jamiya: jamiya)
    }

    func declineInvitation(_ jamiyaId: String) async throws {
        let myId = me.id
        let jamiya = try await change(jamiyaId) { jamiya in
            jamiya.invitedIds = jamiya.invited.filter { $0 != myId }
            jamiya.memberIds.removeAll { $0 == myId }
            jamiya.turns[myId] = nil
        }
        await notify([jamiya.hostId], kind: .invitationDeclined,
                     title: "\(me.fullName) declined your invitation", body: jamiya.name, jamiya: jamiya)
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
        let jamiya = try await change(jamiyaId) { jamiya in
            guard !jamiya.memberIds.contains(myId) else { throw JamiyaError.alreadyMember }
            guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
            guard !jamiya.isFull else { throw JamiyaError.full }
            jamiya.memberIds.append(myId)
        }
        await notify([jamiya.hostId], kind: .general, title: "\(me.fullName) joined \(jamiya.name)",
                     body: "They used your join code. \(jamiya.joinedIds.count) of \(jamiya.memberCount) members are in.",
                     jamiya: jamiya)
    }

    // MARK: - J4 · Turns & start

    func chooseTurn(_ turn: Int, in jamiyaId: String) async throws {
        let myId = me.id
        do {
            try await change(jamiyaId) { jamiya in
                guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
                guard jamiya.allRounds.contains(turn) else { throw JamiyaError.turnTaken }
                if let owner = jamiya.recipient(ofRound: turn), owner != myId { throw JamiyaError.turnTaken }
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
            jamiya.paidThisRound = [:]
        }) else { return }
        try? await NotificationService(store: store)
            .send(to: jamiya.memberIds, kind: .general, module: .jamiya, title: "\(jamiya.name) has started",
                  body: "Pay \(jamiya.monthlyContribution.formatted()) today. Payments and payouts are on the same day every month.",
                  groupId: jamiya.id)
    }

    // MARK: - J6 · Leave before start

    func leave(_ jamiyaId: String) async throws {
        let myId = me.id
        let jamiya: Jamiya
        do {
            jamiya = try await change(jamiyaId) { jamiya in
                guard jamiya.status == .waiting, jamiya.hostId != myId else { throw Skip() }
                jamiya.memberIds.removeAll { $0 == myId }
                jamiya.invitedIds = jamiya.invited.filter { $0 != myId }
                jamiya.turns[myId] = nil
            }
        } catch is Skip {
            return
        }
        await notify([jamiya.hostId], kind: .general, title: "\(me.fullName) left \(jamiya.name)",
                     body: "Their place and turn are free again.", jamiya: jamiya)
    }

    // MARK: - J7 · Active round

    /// Simulated payment: no real money moves. Saved so the group sees who paid.
    func pay(_ jamiyaId: String, method: PaymentRecord.Method) async throws {
        let myId = me.id
        let before = try await latest(jamiyaId)
        guard before.status == .active else { throw JamiyaError.notReady }
        guard !before.hasPaid(myId) else { throw JamiyaError.alreadyPaid }
        let round = before.currentRound
        let record = PaymentRecord(id: store.newId(), payerId: myId, amount: before.monthlyContribution,
                                   method: method, module: .jamiya, groupId: before.id,
                                   round: round, status: .succeeded)
        try await store.create(record, at: "\(FirestorePath.payments)/\(record.id)")
        // Only my own flag changes, so another member paying at the same moment is kept.
        let jamiya = try await change(jamiyaId) { jamiya in
            guard jamiya.status == .active, jamiya.currentRound == round else { throw JamiyaError.notReady }
            jamiya.paidThisRound[myId] = true
        }
        await notify([jamiya.hostId], kind: .paymentReceived,
                     title: "\(me.fullName) paid round \(jamiya.currentRound)", body: jamiya.name, jamiya: jamiya)
    }

    func remind(_ userIds: [String], in jamiya: Jamiya) async {
        await notify(userIds, kind: .reminder, title: "Reminder: \(jamiya.name) payment due",
                     body: "Your \(jamiya.monthlyContribution.formatted()) contribution for round \(jamiya.currentRound) is due \(jamiya.dueDate(ofRound: jamiya.currentRound).benahDay).",
                     jamiya: jamiya)
    }

    /// Host: a member paid outside the app (cash, bank transfer…).
    func markPaidOutside(_ userId: String, in jamiyaId: String) async throws {
        let myId = me.id
        let jamiya = try await change(jamiyaId) { jamiya in
            guard jamiya.hostId == myId else { throw JamiyaError.notHost }
            guard jamiya.status == .active else { throw JamiyaError.notReady }
            jamiya.paidThisRound[userId] = true
        }
        await notify([userId], kind: .paymentReceived,
                     title: "\(me.firstName) marked your round \(jamiya.currentRound) payment as paid",
                     body: jamiya.name, jamiya: jamiya)
    }

    /// Automatic notices, sent once per round by whichever member's app opens the Jam'iya first:
    ///  • from the start of the day before the due day → "due tomorrow" (or "today") to everyone who hasn't paid
    ///  • once the whole due day has passed → "you missed it" to them, "X missed a contribution" to the rest
    /// (A real app would do this on a server at a fixed time; this keeps it simple.)
    func sendAutomaticNotices(_ jamiyaId: String) async {
        guard let current = try? await latest(jamiyaId) else { return }
        let round = current.currentRound
        let due = current.noticeDue()
        guard due != .none, current.joinedIds.contains(where: { !current.hasPaid($0) }) else { return }
        // Claim this round's notice in a transaction: if two members open the Jam'iya at
        // the same moment, only one of them sends it.
        guard let jamiya = try? await change(jamiyaId, { jamiya in
            guard jamiya.status == .active, jamiya.currentRound == round else { throw Skip() }
            switch due {
            case .missed:
                guard jamiya.lateNoticeRound != round else { throw Skip() }
                jamiya.lateNoticeRound = round
                jamiya.remindedRound = round
            case .dueToday, .dueTomorrow:
                guard jamiya.remindedRound != round else { throw Skip() }
                jamiya.remindedRound = round
            case .none:
                throw Skip()
            }
        }) else { return }

        let unpaid = jamiya.joinedIds.filter { !jamiya.hasPaid($0) }
        guard !unpaid.isEmpty else { return }
        let amount = jamiya.monthlyContribution.formatted()
        let dueDate = jamiya.dueDate(ofRound: round)
        if due == .missed {
            await notifyAll(unpaid, kind: .reminder, title: "You missed your \(jamiya.name) payment",
                            body: "Your \(amount) for round \(round) was due \(dueDate.benahDay). Please pay as soon as you can.",
                            jamiya: jamiya)
            for missed in unpaid {
                let others = jamiya.joinedIds.filter { $0 != missed }
                let missedName = await name(of: missed)
                await notifyAll(others, kind: .general,
                                title: "\(missedName) missed a contribution",
                                body: "\(jamiya.name) · round \(round)", jamiya: jamiya)
            }
        } else {
            await notifyAll(unpaid, kind: .paymentDue,
                            title: "\(jamiya.name): payment due \(due == .dueToday ? "today" : "tomorrow")",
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

    private func name(of userId: String) async -> String {
        (try? await store.get(AppUser.self, at: FirestorePath.user(userId)))?.fullName ?? "A member"
    }

    /// Host: payout done, move to the next round (or finish after the last one).
    func nextRound(_ jamiyaId: String) async throws {
        let myId = me.id
        let jamiya = try await change(jamiyaId) { jamiya in
            guard jamiya.hostId == myId else { throw JamiyaError.notHost }
            guard jamiya.status == .active else { throw JamiyaError.notReady }
            if jamiya.currentRound >= jamiya.memberCount {
                jamiya.status = .completed
            } else {
                jamiya.currentRound += 1
                jamiya.paidThisRound = [:]
            }
        }
        if jamiya.status == .completed {
            await notify(jamiya.memberIds, kind: .general, title: "\(jamiya.name) is complete",
                         body: "Every member has received their payout.", jamiya: jamiya)
        } else {
            await notify(jamiya.memberIds, kind: .paymentDue,
                         title: "\(jamiya.name): round \(jamiya.currentRound) has started",
                         body: "Pay \(jamiya.monthlyContribution.formatted()) by \(jamiya.dueDate(ofRound: jamiya.currentRound).benahDay).",
                         jamiya: jamiya)
        }
    }

    // MARK: - J8 · Direct swap

    func requestDirectSwap(in jamiya: Jamiya, with userId: String, message: String,
                           existing: [SwapRequest]) async throws {
        guard !existing.contains(where: { $0.fromUserId == me.id && $0.status == .pending }) else {
            throw JamiyaError.pendingRequest
        }
        guard let mine = jamiya.turns[me.id], let theirs = jamiya.turns[userId],
              jamiya.canSwap(round: mine), jamiya.canSwap(round: theirs) else { throw JamiyaError.swapNotPossible }
        let request = SwapRequest(id: store.newId(), fromUserId: me.id, toUserIds: [userId], kind: .direct,
                                  message: message.isEmpty ? nil : message, fromRound: mine)
        try await store.create(request, at: swapPath(jamiya.id, request.id))
        await notify([userId], kind: .swapRequest, title: "\(me.fullName) asked to swap turns",
                     body: "\(jamiya.name) · their \(jamiya.roundText(mine)) for your \(jamiya.roundText(theirs))",
                     jamiya: jamiya, referenceId: request.id)
    }

    // MARK: - J9 · Group swap

    func requestGroupSwap(in jamiya: Jamiya, wantsLater: Bool, message: String,
                          existing: [SwapRequest]) async throws {
        guard !existing.contains(where: { $0.fromUserId == me.id && $0.status == .pending }) else {
            throw JamiyaError.pendingRequest
        }
        guard let mine = jamiya.turns[me.id], jamiya.canSwap(round: mine) else { throw JamiyaError.swapNotPossible }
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
                let jamiya = try await swapTurns(current.fromUserId, myId, in: jamiyaId, expectedRound: current.fromRound)
                try await changeSwap(current, in: jamiyaId) { updated in
                    updated.status = .accepted
                    updated.acceptedBy = myId
                }
                await notify([current.fromUserId], kind: .swapAccepted, title: "\(me.fullName) accepted your swap",
                             body: "Your turn is now \(jamiya.roundText(jamiya.turns[current.fromUserId] ?? 0)).",
                             jamiya: jamiya)
            } else {
                try await changeSwap(current, in: jamiyaId) { updated in
                    guard updated.status == .pending else { throw JamiyaError.requestClosed }
                    updated.status = .declined
                }
                let jamiya = try await latest(jamiyaId)
                await notify([current.fromUserId], kind: .swapDeclined, title: "\(me.fullName) declined your swap",
                             body: "Your turn stays the same.", jamiya: jamiya)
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

    func cancel(_ request: SwapRequest, in jamiyaId: String) async throws {
        guard request.fromUserId == me.id else { throw JamiyaError.requestClosed }
        try await changeSwap(request, in: jamiyaId) { updated in
            guard updated.status == .pending else { throw JamiyaError.requestClosed }
            updated.status = .cancelled
        }
    }

    /// Swaps two members' turns. Fails if a turn is already paid out or the asker's
    /// turn changed since they asked.
    private func swapTurns(_ a: String, _ b: String, in jamiyaId: String, expectedRound: Int?) async throws -> Jamiya {
        try await change(jamiyaId) { jamiya in
            guard let turnA = jamiya.turns[a], let turnB = jamiya.turns[b],
                  jamiya.canSwap(round: turnA), jamiya.canSwap(round: turnB) else { throw JamiyaError.swapNotPossible }
            if let expectedRound, expectedRound != turnA { throw JamiyaError.swapNotPossible }
            jamiya.turns[a] = turnB
            jamiya.turns[b] = turnA
        }
    }
}

/// Thrown inside a transaction to stop without saving and without an error message.
private struct Skip: Error {}

/// Lets a transaction's edit hand a value back out (the edit may run several times;
/// the last run wins, which is the one that was saved).
private final class Captured<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}
