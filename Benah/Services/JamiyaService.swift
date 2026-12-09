// JamiyaService.swift
// Every change a Jam'iya screen makes is saved here, so the screens stay simple
// and all the rules (who can do what, when) live in one place.
//
// 📘 Learning note
// Each function reads the NEWEST copy of the Jam'iya right before changing it.
// Other members may have changed it a second ago (taken a turn, paid...), and
// saving an old copy would undo their change.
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
        try await store.set(jamiya, at: path(jamiya.id))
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
        var jamiya = try await latest(jamiyaId)
        let newIds = userIds.filter { !jamiya.memberIds.contains($0) }
        guard jamiya.memberIds.count + newIds.count <= jamiya.memberCount else { throw JamiyaError.full }
        jamiya.memberIds += newIds
        jamiya.invitedIds = jamiya.invited + newIds
        try await store.set(jamiya, at: path(jamiya.id))
        await notify(newIds, kind: .invitation, title: "\(me.fullName) invited you to \(jamiya.name)",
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
        var jamiya = try await latest(request.groupId)
        guard jamiya.hostId == me.id else { throw JamiyaError.notHost }
        if !jamiya.memberIds.contains(request.requesterId) {
            guard !jamiya.isFull else { throw JamiyaError.full }
            jamiya.memberIds.append(request.requesterId)
            try await store.set(jamiya, at: path(jamiya.id))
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
        var jamiya = try await latest(jamiyaId)
        guard jamiya.hostId == me.id else { throw JamiyaError.notHost }
        guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
        guard memberCount >= jamiya.minimumMemberCount else { throw JamiyaError.tooFewPlaces(jamiya.minimumMemberCount) }
        let amountChanged = jamiya.monthlyContribution != monthly || jamiya.memberCount != memberCount
            || jamiya.startDate != startDate
        jamiya.startDate = startDate
        jamiya.name = name
        jamiya.description = description
        jamiya.memberCount = memberCount
        jamiya.monthlyContribution = monthly
        try await store.set(jamiya, at: path(jamiya.id))
        if amountChanged {
            await notify(jamiya.memberIds, kind: .general, title: "\(jamiya.name) was updated",
                         body: "Now \(monthly.formatted()) a month · \(memberCount) members · starts \(startDate.benahDay).",
                         jamiya: jamiya)
        }
    }

    /// Host removes someone (joined or invited) before the start.
    func removeMember(_ userId: String, from jamiyaId: String) async throws {
        var jamiya = try await latest(jamiyaId)
        guard jamiya.hostId == me.id, userId != me.id else { throw JamiyaError.notHost }
        guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
        jamiya.memberIds.removeAll { $0 == userId }
        jamiya.invitedIds = jamiya.invited.filter { $0 != userId }
        jamiya.turns[userId] = nil
        try await store.set(jamiya, at: path(jamiya.id))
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
        var jamiya = try await latest(jamiyaId)
        jamiya.invitedIds = jamiya.invited.filter { $0 != me.id }
        try await store.set(jamiya, at: path(jamiya.id))
        await notify([jamiya.hostId], kind: .general, title: "\(me.fullName) joined \(jamiya.name)",
                     body: "\(jamiya.joinedIds.count) of \(jamiya.memberCount) members have joined.", jamiya: jamiya)
    }

    func declineInvitation(_ jamiyaId: String) async throws {
        var jamiya = try await latest(jamiyaId)
        jamiya.invitedIds = jamiya.invited.filter { $0 != me.id }
        jamiya.memberIds.removeAll { $0 == me.id }
        jamiya.turns[me.id] = nil
        try await store.set(jamiya, at: path(jamiya.id))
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
        var jamiya = try await latest(jamiyaId)
        guard !jamiya.memberIds.contains(me.id) else { throw JamiyaError.alreadyMember }
        guard jamiya.status == .waiting else { throw JamiyaError.alreadyStarted }
        guard !jamiya.isFull else { throw JamiyaError.full }
        jamiya.memberIds.append(me.id)
        try await store.set(jamiya, at: path(jamiya.id))
        await notify([jamiya.hostId], kind: .general, title: "\(me.fullName) joined \(jamiya.name)",
                     body: "They used your join code. \(jamiya.joinedIds.count) of \(jamiya.memberCount) members are in.",
                     jamiya: jamiya)
    }

    // MARK: - J4 · Turns & start

    func chooseTurn(_ turn: Int, in jamiyaId: String) async throws {
        var jamiya = try await latest(jamiyaId)
        if let owner = jamiya.recipient(ofRound: turn), owner != me.id { throw JamiyaError.turnTaken }
        jamiya.turns[me.id] = turn
        try await store.set(jamiya, at: path(jamiya.id))
    }

    /// Starts the Jam'iya on its start date once everyone has joined. Anyone without a turn
    /// gets a free one at random. Runs from whichever member's app opens it first.
    func autoStartIfDue(_ jamiyaId: String) async {
        guard var jamiya = try? await latest(jamiyaId), jamiya.isDueToStart else { return }
        var free = jamiya.freeTurns.shuffled()
        for uid in jamiya.memberIds where jamiya.turns[uid] == nil {
            guard let turn = free.popLast() else { break }
            jamiya.turns[uid] = turn
        }
        jamiya.status = .active
        jamiya.currentRound = 1
        jamiya.paidThisRound = [:]
        guard (try? await store.set(jamiya, at: path(jamiya.id))) != nil else { return }
        try? await NotificationService(store: store)
            .send(to: jamiya.memberIds, kind: .general, module: .jamiya, title: "\(jamiya.name) has started",
                  body: "Pay \(jamiya.monthlyContribution.formatted()) today. Payments and payouts are on the same day every month.",
                  groupId: jamiya.id)
    }

    // MARK: - J6 · Leave before start

    func leave(_ jamiyaId: String) async throws {
        var jamiya = try await latest(jamiyaId)
        guard jamiya.status == .waiting, jamiya.hostId != me.id else { return }
        jamiya.memberIds.removeAll { $0 == me.id }
        jamiya.invitedIds = jamiya.invited.filter { $0 != me.id }
        jamiya.turns[me.id] = nil
        try await store.set(jamiya, at: path(jamiya.id))
        await notify([jamiya.hostId], kind: .general, title: "\(me.fullName) left \(jamiya.name)",
                     body: "Their place and turn are free again.", jamiya: jamiya)
    }

    // MARK: - J7 · Active round

    /// Simulated payment: no real money moves. Saved so the group sees who paid.
    func pay(_ jamiyaId: String, method: PaymentRecord.Method) async throws {
        var jamiya = try await latest(jamiyaId)
        guard !jamiya.hasPaid(me.id) else { throw JamiyaError.alreadyPaid }
        let record = PaymentRecord(id: store.newId(), payerId: me.id, amount: jamiya.monthlyContribution,
                                   method: method, module: .jamiya, groupId: jamiya.id,
                                   round: jamiya.currentRound, status: .succeeded)
        try await store.set(record, at: "\(FirestorePath.payments)/\(record.id)")
        jamiya.paidThisRound[me.id] = true
        try await store.set(jamiya, at: path(jamiya.id))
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
        var jamiya = try await latest(jamiyaId)
        guard jamiya.hostId == me.id else { throw JamiyaError.notHost }
        jamiya.paidThisRound[userId] = true
        try await store.set(jamiya, at: path(jamiya.id))
        await notify([userId], kind: .paymentReceived,
                     title: "\(me.firstName) marked your round \(jamiya.currentRound) payment as paid",
                     body: jamiya.name, jamiya: jamiya)
    }

    /// Automatic notices, sent once per round by whichever member's app opens the Jam'iya first:
    ///  • from the start of the day before the due day → "due tomorrow" (or "today") to everyone who hasn't paid
    ///  • once the whole due day has passed → "you missed it" to them, "X missed a contribution" to the rest
    /// (A real app would do this on a server at a fixed time; this keeps it simple.)
    func sendAutomaticNotices(_ jamiyaId: String) async {
        guard var jamiya = try? await latest(jamiyaId), jamiya.status == .active else { return }
        let round = jamiya.currentRound
        let due = jamiya.dueDate(ofRound: round)
        let unpaid = jamiya.joinedIds.filter { !jamiya.hasPaid($0) }
        guard !unpaid.isEmpty else { return }
        let amount = jamiya.monthlyContribution.formatted()

        if Date.now > due {
            guard jamiya.lateNoticeRound != round else { return }
            jamiya.lateNoticeRound = round
            jamiya.remindedRound = round
            guard (try? await store.set(jamiya, at: path(jamiya.id))) != nil else { return }
            await notifyAll(unpaid, kind: .reminder, title: "You missed your \(jamiya.name) payment",
                            body: "Your \(amount) for round \(round) was due \(due.benahDay). Please pay as soon as you can.",
                            jamiya: jamiya)
            for missed in unpaid {
                let others = jamiya.joinedIds.filter { $0 != missed }
                let missedName = await name(of: missed)
                await notifyAll(others, kind: .general,
                                title: "\(missedName) missed a contribution",
                                body: "\(jamiya.name) · round \(round)", jamiya: jamiya)
            }
        } else if let dayBefore = Calendar.current.date(byAdding: .day, value: -1, to: jamiya.dueDayStart(ofRound: round)),
                  Date.now >= dayBefore {
            guard jamiya.remindedRound != round else { return }
            jamiya.remindedRound = round
            guard (try? await store.set(jamiya, at: path(jamiya.id))) != nil else { return }
            let today = Date.now >= jamiya.dueDayStart(ofRound: round)
            await notifyAll(unpaid, kind: .paymentDue,
                            title: "\(jamiya.name): payment due \(today ? "today" : "tomorrow")",
                            body: "Your \(amount) for round \(round) is due \(due.benahDay).", jamiya: jamiya)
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
        var jamiya = try await latest(jamiyaId)
        guard jamiya.hostId == me.id else { throw JamiyaError.notHost }
        if jamiya.currentRound >= jamiya.memberCount {
            jamiya.status = .completed
            try await store.set(jamiya, at: path(jamiya.id))
            await notify(jamiya.memberIds, kind: .general, title: "\(jamiya.name) is complete",
                         body: "Every member has received their payout.", jamiya: jamiya)
        } else {
            jamiya.currentRound += 1
            jamiya.paidThisRound = [:]
            try await store.set(jamiya, at: path(jamiya.id))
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
        try await store.set(request, at: swapPath(jamiya.id, request.id))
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
        try await store.set(request, at: swapPath(jamiya.id, request.id))
        await notify(targets, kind: .swapRequest,
                     title: "\(me.fullName) would like \(wantsLater ? "a later" : "an earlier") turn",
                     body: "\(jamiya.name) · they have \(jamiya.roundText(mine))", jamiya: jamiya, referenceId: request.id)
    }

    /// Group request: the asker picks one of the members who accepted.
    func completeGroupSwap(_ request: SwapRequest, with userId: String, in jamiyaId: String) async throws {
        guard request.status == .pending, request.fromUserId == me.id else { throw JamiyaError.requestClosed }
        let jamiya = try await swapTurns(me.id, userId, in: jamiyaId, expectedRound: request.fromRound)
        var updated = request
        updated.status = .accepted
        updated.acceptedBy = userId
        try await store.set(updated, at: swapPath(jamiyaId, request.id))
        await notify([userId], kind: .swapAccepted, title: "You swapped turns with \(me.fullName)",
                     body: "Your turn is now \(jamiya.roundText(jamiya.turns[userId] ?? 0)).", jamiya: jamiya)
        let others = (request.acceptedIds ?? []).filter { $0 != userId }
        await notify(others, kind: .general, title: "\(me.firstName) swapped with someone else",
                     body: "Your turn stays the same. Thanks for offering.", jamiya: jamiya)
    }

    // MARK: - Answering a swap (both kinds)

    func respond(to request: SwapRequest, accept: Bool, in jamiyaId: String) async throws {
        guard let current = try await store.get(SwapRequest.self, at: swapPath(jamiyaId, request.id)),
              current.status == .pending else { throw JamiyaError.requestClosed }
        var updated = current

        if current.kind == .direct {
            if accept {
                let jamiya = try await swapTurns(current.fromUserId, me.id, in: jamiyaId, expectedRound: current.fromRound)
                updated.status = .accepted
                updated.acceptedBy = me.id
                try await store.set(updated, at: swapPath(jamiyaId, current.id))
                await notify([current.fromUserId], kind: .swapAccepted, title: "\(me.fullName) accepted your swap",
                             body: "Your turn is now \(jamiya.roundText(jamiya.turns[current.fromUserId] ?? 0)).",
                             jamiya: jamiya)
            } else {
                updated.status = .declined
                try await store.set(updated, at: swapPath(jamiyaId, current.id))
                let jamiya = try await latest(jamiyaId)
                await notify([current.fromUserId], kind: .swapDeclined, title: "\(me.fullName) declined your swap",
                             body: "Your turn stays the same.", jamiya: jamiya)
            }
        } else {
            if accept {
                updated.acceptedIds = (current.acceptedIds ?? []) + [me.id]
            } else {
                updated.declinedIds = (current.declinedIds ?? []) + [me.id]
            }
            try await store.set(updated, at: swapPath(jamiyaId, current.id))
            if accept {
                let jamiya = try await latest(jamiyaId)
                await notify([current.fromUserId], kind: .swapAccepted,
                             title: "\(me.fullName) can swap with you",
                             body: "Open \(jamiya.name) to choose who to swap with.", jamiya: jamiya)
            }
        }
    }

    func cancel(_ request: SwapRequest, in jamiyaId: String) async throws {
        guard request.fromUserId == me.id, request.status == .pending else { throw JamiyaError.requestClosed }
        var updated = request
        updated.status = .cancelled
        try await store.set(updated, at: swapPath(jamiyaId, request.id))
    }

    /// Swaps two members' turns. Fails if a turn is already paid out or the asker's
    /// turn changed since they asked.
    private func swapTurns(_ a: String, _ b: String, in jamiyaId: String, expectedRound: Int?) async throws -> Jamiya {
        var jamiya = try await latest(jamiyaId)
        guard let turnA = jamiya.turns[a], let turnB = jamiya.turns[b],
              jamiya.canSwap(round: turnA), jamiya.canSwap(round: turnB) else { throw JamiyaError.swapNotPossible }
        if let expectedRound, expectedRound != turnA { throw JamiyaError.swapNotPossible }
        jamiya.turns[a] = turnB
        jamiya.turns[b] = turnA
        try await store.set(jamiya, at: path(jamiya.id))
        return jamiya
    }
}
