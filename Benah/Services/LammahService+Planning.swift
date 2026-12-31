// LammahService+Planning.swift
// Everything that happens to a Lammah after it is created. The screens call these and the
// rules (who can do what, and in which stage) live here, the same way as in JamiyaService.
//
// The Lammah moves through these steps:
//   people first: collectingAvailability → dateVote → venueVote → confirmed → completed
//   place first:  collectingAvailability → dateVote → confirmed → completed
//                 (the place is chosen when it is created)
//
//   L3  members share their free days              saveAvailability
//   L4  host opens the vote on a few days          startDateVote
//       or changes the days and votes again        editDates
//   L5  members vote, results show                 voteDate (the app confirms a clear winner)
//   L6  host picks a tied day                      chooseTiedDay
//   L7  places: host adds, members suggest + vote  addVenue / openVenueVote / voteVenue / confirmVenue
//   L8  children, costs                            setChildren / saveCosts / optIn
//   L9  finish or cancel                           complete  (delete is in LammahService.swift)

import Foundation

@MainActor
extension LammahService {
    // MARK: - Reading

    /// Live copy of one Lammah I'm part of. Sends nil if I'm no longer in it (or it was deleted).
    func watch(_ id: String) -> AsyncThrowingStream<Lammah?, Error> {
        let store = store
        let myId = me.id
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await items in store.listen(Lammah.self, in: FirestorePath.lammahs,
                                                        whereArray: "participantIds", contains: myId) {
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

    /// The newest saved copy, read straight away (used to refresh a screen right after a save).
    func fetch(_ id: String) async -> Lammah? {
        try? await store.get(Lammah.self, at: path(id))
    }

    // MARK: - A tapped notification

    /// Checks the Lammah a notification is about, so the screen can open it or explain why not.
    /// Throws when it can't be checked (no connection).
    func check(_ notification: AppNotification) async throws -> (result: LammahNotificationResult, title: String?) {
        let id = notification.groupId ?? ""
        let mine = try await store.list(Lammah.self, in: FirestorePath.lammahs,
                                        whereArray: "participantIds", contains: me.id)
        if let lammah = mine.first(where: { $0.id == id }) {
            return (.of(lammah, topic: LammahReminderTopic(notification), me: me.id), lammah.title)
        }
        // Not in my list: offline data can be incomplete, so only trust this with a connection.
        guard Connectivity.shared.isOnline else { throw URLError(.notConnectedToInternet) }
        // Still readable means it exists and I left it. A deleted one can't be read at all.
        if let other = try? await store.get(Lammah.self, at: path(id)) { return (.notMember, other.title) }
        return (.deleted, nil)
    }

    // MARK: - Shared helpers

    /// Reads the newest copy, edits it and saves it in one transaction (see DataStore.update).
    @discardableResult
    func change(_ id: String, _ edit: @escaping @Sendable (inout Lammah) throws -> Void) async throws -> Lammah {
        do {
            return try await store.update(Lammah.self, at: path(id), edit)
        } catch DataStoreError.notFound {
            throw LammahError.notFound
        }
    }

    /// A failed notification never undoes the change itself, so errors are ignored.
    func notify(_ userIds: [String], kind: AppNotification.Kind, title: String, body: String, lammah: Lammah,
                reminder: LammahReminderTopic? = nil, reference: String? = nil) async {
        // Nothing but the invitation itself reaches someone who hasn't accepted it.
        let others = userIds.filter { $0 != me.id && !lammah.invitedIds.contains($0) }
        guard !others.isEmpty else { return }
        try? await NotificationService(store: store)
            .send(to: others, kind: kind, module: .lammah, title: title, body: body,
                  groupId: lammah.id, referenceId: reminder?.rawValue ?? reference, from: me.id)
    }

    // MARK: - Invitations (invited member)

    func acceptInvitation(_ lammahId: String) async throws {
        guard !me.isLimited else { throw AccountLimitError.restricted }
        try await GroupReview.ensureOpen(lammahId, store: store)
        try await PauseCheck.ensureAllowed(.lammah, .join, me: me, store: store)
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.stage != .completed else { throw LammahError.closed }
            lammah.invitedIds.removeAll { $0 == myId }
        }
        await notify([lammah.hostId], kind: .general, title: "\(me.fullName) joined \(lammah.title)",
                     body: "\(lammah.memberCount) of \(lammah.participantIds.count) have joined.", lammah: lammah)
        await settleAfterJoining(lammahId)
    }

    /// The person who just joined may be the only one left to vote.
    func settleAfterJoining(_ lammahId: String) async {
        guard let before = try? await store.get(Lammah.self, at: path(lammahId)) else { return }
        if before.venueSelectedBeforeLastVote != nil {
            if let lammah = try? await change(lammahId, { $0.settleVenueVote() }), let place = lammah.confirmedVenue {
                await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is confirmed",
                             body: "\(lammah.confirmedWhenText ?? "Date set") at \(place.name).", lammah: lammah)
            }
            return
        }
        guard before.stage == .dateVote else { return }
        var after = before
        after.settleDateVote()
        guard after.confirmedDate != nil,
              let lammah = try? await change(lammahId, { $0.settleDateVote() }),
              let day = lammah.confirmedDate else { return }
        await notifyDateSet(day, lammah: lammah)
    }

    /// Declines or leaves the Lammah: removes me from the people, my days and my votes.
    /// The host leaves with `leaveAsHost`, which hands the Lammah over first.
    func declineInvitation(_ lammahId: String) async throws {
        let myId = me.id
        // Told first, while I'm still in it (the rules only allow notifications in a group).
        if let before = try? await store.get(Lammah.self, at: path(lammahId)), before.hostId != myId {
            let invited = before.invitedIds.contains(myId)
            guard invited || !before.isCancelled else { throw LammahError.wrongStage }
            if before.closesWhenSomeoneLeaves {
                await notifyClosedAlone(before.hostId, lammah: before)
            } else {
                await notify([before.hostId], kind: .invitationDeclined,
                             title: invited ? "\(me.fullName) can't join \(before.title)" : "\(me.fullName) left \(before.title)",
                             body: invited ? "They declined the invitation." : "They left the Lammah.", lammah: before)
            }
        }
        await notifyIfLeavingAgreesADate(myId, path(lammahId))
        _ = try await change(lammahId) { lammah in
            guard lammah.hostId != myId else { throw LammahError.invalid("Choose who hosts before you leave") }
            lammah.removePerson(myId)
            // One person left: it closes on the host's app, so nothing is decided.
            guard lammah.participantIds.count > 1 else { return }
            // The dates or a vote may only have been waiting for me.
            lammah.applyDatePlan()
            lammah.settleDateVote()
            lammah.settleVenueVote()
        }
    }

    /// Tells the last person left that the Lammah closed. Their app then closes it (LammahAutoClose).
    private func notifyClosedAlone(_ userId: String, lammah: Lammah) async {
        await notify([userId], kind: .general, title: "\(lammah.title) was closed",
                     body: "\(me.fullName) isn't in it any more, so you were the only one left.", lammah: lammah,
                     reference: DeviceNotificationContent.lammahClosed)
    }

    /// Host: hands the Lammah to another member and leaves. `newHostId` nil = pick one at
    /// random. Only people who have joined can host. The new host is told.
    func leaveAsHost(_ lammahId: String, newHostId: String?) async throws {
        let myId = me.id
        guard let before = try await store.get(Lammah.self, at: path(lammahId)) else { throw LammahError.notFound }
        guard before.hostId == myId else { throw LammahError.notHost }
        guard !before.isOver else { throw LammahError.wrongStage }
        let others = before.memberIds.filter { $0 != myId }
        guard let newHost = newHostId ?? others.randomElement(), others.contains(newHost) else {
            throw LammahError.invalid("Nobody else has joined yet. Delete the Lammah instead.")
        }
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.memberIds.contains(newHost) else {
                throw LammahError.invalid("That person is no longer in this Lammah")
            }
            lammah.hostId = newHost
        }
        // The join code belongs to the host, so it moves too (only the old host may move it).
        let code = JoinCode(id: JamiyaService.normalised(lammah.joinCode), module: .lammah,
                            groupId: lammah.id, hostId: newHost)
        try? await store.set(code, at: FirestorePath.joinCode(code.id))
        // Sent while I'm still in it (the rules only allow notifications in a group).
        if lammah.closesWhenSomeoneLeaves {
            await notifyClosedAlone(newHost, lammah: lammah)
        } else {
            await notify([newHost], kind: .general, title: "You're now the host of \(lammah.title)",
                         body: "\(me.fullName) left and the Lammah is yours to organise.", lammah: lammah,
                         reference: DeviceNotificationContent.newLammahHost)
        }
        await notifyIfLeavingAgreesADate(myId, path(lammahId))
        _ = try await change(lammahId) { lammah in
            lammah.removePerson(myId)
            guard lammah.participantIds.count > 1 else { return }
            lammah.applyDatePlan()
            lammah.settleDateVote()
            lammah.settleVenueVote()
        }
    }

    /// Host: removes someone at any point before the Lammah is over.
    func removeMember(_ userId: String, from lammahId: String) async throws {
        let myId = me.id
        guard let before = try await store.get(Lammah.self, at: path(lammahId)) else { throw LammahError.notFound }
        guard before.hostId == myId else { throw LammahError.notHost }
        guard !before.isOver else { throw LammahError.wrongStage }
        guard userId != myId, before.participantIds.contains(userId) else { return }
        // Told first, while they're still in it (the rules only allow notifications in a group).
        await notify([userId], kind: .general, title: "You were removed from \(before.title)",
                     body: "\(me.firstName) removed you from this Lammah.", lammah: before)
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            lammah.removePerson(userId)
            // Only the host is left: it closes.
            if lammah.shouldCloseAlone(for: myId) {
                lammah.stage = .completed
                return
            }
            // The dates or a vote may only have been waiting for them.
            lammah.applyDatePlan()
            lammah.settleDateVote()
            lammah.settleVenueVote()
        }
        if before.stage == .collectingAvailability, let day = lammah.confirmedDate {
            await notifyAgreedDate(day, lammah: lammah)
        } else if before.stage == .dateVote, let day = lammah.confirmedDate {
            await notifyDateSet(day, lammah: lammah)
        }
    }

    /// I've seen that the date doesn't suit me. I stay in unless I leave myself.
    func stayDespiteDate(_ lammahId: String) async throws {
        let myId = me.id
        try await change(lammahId) { lammah in
            var staying = lammah.stayingIds ?? []
            if !staying.contains(myId) { staying.append(myId) }
            lammah.stayingIds = staying
            lammah.unavailableIds?.removeAll { $0 == myId }
        }
    }

    // MARK: - L3 · Share my free days (people first)

    /// Saves the days (and parts of the day) I'm free. Only offered days count. Sending an empty
    /// list means none of the days work for me, so the group knows not to wait for a vote from me.
    /// `skip` = "I'm not sure yet": nothing is counted for or against, and nobody waits for me.
    func saveAvailability(_ lammahId: String, days: [DayTimes], skip: Bool = false) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.stage == .collectingAvailability else { throw LammahError.wrongStage }
            let offered = Set(lammah.candidateDates.map(BenahTime.startOfDay))
            // Members can only pick from the times the host offered for that day.
            let clean = skip ? [] : days
                .map { DayTimes(day: BenahTime.startOfDay($0.day),
                                parts: Set($0.parts).intersection(lammah.offeredParts(on: $0.day)).sorted()) }
                .filter { offered.contains($0.day) && !$0.parts.isEmpty }
                .sorted { $0.day < $1.day }
            lammah.availability[myId] = clean
            // New days from someone who was being left out count again.
            lammah.movedOnWithoutIds?.removeAll { $0 == myId }
            lammah.staleAvailabilityIds?.removeAll { $0 == myId }
            if lammah.staleAvailabilityIds?.isEmpty == true { lammah.staleAvailabilityIds = nil }
            var unavailable = lammah.unavailableIds ?? []
            if clean.isEmpty && !skip {
                if !unavailable.contains(myId) { unavailable.append(myId) }
            } else {
                unavailable.removeAll { $0 == myId }
            }
            lammah.unavailableIds = unavailable.isEmpty ? nil : unavailable
            var skipped = lammah.skipped.filter { $0 != myId }
            if skip { skipped.append(myId) }
            lammah.skippedIds = skipped.isEmpty ? nil : skipped
            // The last answer in: the app picks the day, or the days to vote on (see Lammah.datePlan).
            lammah.applyDatePlan()
        }
        switch lammah.stage {
        case .dateVote:
            break // saving free days never opens a vote
        case .venueVote, .confirmed:
            if let day = lammah.confirmedDate {
                await notifyAgreedDate(day, lammah: lammah)
            }
        case .collectingAvailability:
            if lammah.needsHostDayDecision {
                // A draw, or no day that works: the host decides what to do.
                let title: String
                let body: String
                switch lammah.datePlan {
                case _ where lammah.hasNoWorkableTime:
                    title = lammah.nobodyMatches ? "\(lammah.noMatchText.title) in \(lammah.title)"
                        : "No good time in \(lammah.title)"
                    body = lammah.nobodyMatches ? "\(lammah.noMatchText.message) Edit the free days."
                        : "Edit the free days to offer better options."
                case .draw:
                    title = "It's a draw in \(lammah.title)"
                    body = lammah.canVoteOnDraw ? "Choose a date or open a vote." : "Choose a date or edit the free days."
                case .timeClash(let day):
                    let text = lammah.timeClashText(on: day)
                    title = "\(text.title) in \(lammah.title)"
                    body = text.message
                default:
                    title = "Everyone shared their days"
                    body = "No day suits everyone yet. Check the days for \(lammah.title)."
                }
                await notify([lammah.hostId], kind: .general, title: title, body: body, lammah: lammah)
            }
        case .completed:
            break
        }
    }

    /// Host: takes the one day everyone agrees on. Saving the last answer does this by itself;
    /// this covers a Lammah where the last person left without answering.
    func selectAgreedDate(_ lammahId: String) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.canSelectAgreedDate else { throw LammahError.wrongStage }
            lammah.applyDatePlan()
        }
        if let day = lammah.confirmedDate { await notifyAgreedDate(day, lammah: lammah) }
    }

    /// Someone leaving can be what settles the date. Told before they go, because only people
    /// still in the Lammah can send its notifications.
    private func notifyIfLeavingAgreesADate(_ userId: String, _ path: String) async {
        guard let before = try? await store.get(Lammah.self, at: path),
              before.stage == .collectingAvailability || before.stage == .dateVote,
              !before.closesWhenSomeoneLeaves else { return }
        var after = before
        after.removePerson(userId)
        after.applyDatePlan()
        after.settleDateVote()
        guard let day = after.confirmedDate else { return }
        if before.stage == .collectingAvailability { await notifyAgreedDate(day, lammah: after) }
        else { await notifyDateSet(day, lammah: after) }
    }

    private func notifyAgreedDate(_ day: Date, lammah: Lammah) async {
        let next = lammah.stage == .venueVote ? " Next: choose where to meet." : ""
        let suitsAll = Set(lammah.memberIds).isSubset(of: lammah.availableMembers(on: day))
        await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is on \(day.lammahShortDay)",
                     body: "Everyone \(suitsAll ? "" : "who shared days ")is free that day, so it's selected.\(next)", lammah: lammah)
    }

    // MARK: - Remind people who haven't shared their days

    /// Host: nudges the members who haven't shared their days yet. Returns how many people were reminded.
    @discardableResult
    func remindAvailability(_ lammahId: String) async throws -> Int {
        guard let lammah = try await store.get(Lammah.self, at: path(lammahId)) else { throw LammahError.notFound }
        guard lammah.hostId == me.id else { throw LammahError.notHost }
        guard lammah.stage == .collectingAvailability else { throw LammahError.wrongStage }
        let waiting = lammah.waitingForAvailabilityIncludingInvited.filter { !lammah.invitedIds.contains($0) }
        guard !waiting.isEmpty else { throw LammahError.invalid("Everyone who joined has shared their days") }
        await notify(waiting, kind: .reminder, title: "\(me.firstName) is waiting for your days",
                     body: "Pick the days you're free for \(lammah.title).", lammah: lammah, reminder: .availability)
        return waiting.count
    }

    /// Host: nudges the members who haven't answered about children. Returns how many.
    @discardableResult
    func remindAttendance(_ lammahId: String) async throws -> Int {
        guard let lammah = try await store.get(Lammah.self, at: path(lammahId)) else { throw LammahError.notFound }
        guard lammah.hostId == me.id else { throw LammahError.notHost }
        guard lammah.stage == .confirmed, !lammah.isFinalised, !lammah.isOver else { throw LammahError.wrongStage }
        let waiting = lammah.waitingForAttendance.filter { $0 != me.id }
        guard !waiting.isEmpty else { throw LammahError.invalid("Everyone has already answered") }
        await notify(waiting, kind: .reminder, title: "\(me.firstName) is waiting for your answer",
                     body: "Are any children coming with you to \(lammah.title)?", lammah: lammah, reminder: .attendance)
        return waiting.count
    }

    /// Host: nudges the members who haven't voted yet (date or place vote). Returns how many.
    @discardableResult
    func remindToVote(_ lammahId: String) async throws -> Int {
        guard let lammah = try await store.get(Lammah.self, at: path(lammahId)) else { throw LammahError.notFound }
        guard lammah.hostId == me.id else { throw LammahError.notHost }
        let waiting: [String]
        let what: String
        let topic: LammahReminderTopic
        switch lammah.stage {
        case .dateVote: waiting = lammah.waitingForDateVote; what = "a date"; topic = .dateVote
        case .venueVote where lammah.isVenueVoteOpen:
            waiting = lammah.waitingForVenueVote; what = "a place"; topic = .venueVote
        default: throw LammahError.wrongStage
        }
        // Those asked to choose again get a reminder that says so.
        let asked = lammah.pendingRevoteIds.isEmpty ? topic : .revote
        let others = waiting.filter { $0 != me.id }
        guard !others.isEmpty else { throw LammahError.invalid("Everyone has already voted") }
        await notify(others, kind: .reminder, title: "\(me.firstName) is waiting for your vote",
                     body: "Vote on \(what) for \(lammah.title).", lammah: lammah, reminder: asked)
        return others.count
    }

    /// Host: goes on without the people the dates don't work for. The one day left is confirmed,
    /// several days go to a vote (which includes everyone who has any free day).
    func continueWithoutMissing(_ lammahId: String) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.needsHostDayDecision else { throw LammahError.wrongStage }
            guard !lammah.hasNoWorkableTime else { throw LammahError.invalid("No time works well. Edit the free days.") }
            guard lammah.canVoteOnDraw else { throw LammahError.invalid("There are more options than voters. Choose one or edit the free days.") }
            let days = lammah.suggestedVoteDays
            guard let first = days.first else { throw LammahError.invalid("Nobody is free on these dates. Change the dates.") }
            let leftOut = lammah.membersWithNone(of: days)
            lammah.movedOnWithoutIds = leftOut.isEmpty ? nil : leftOut
            if days.count == 1 {
                lammah.confirmDay(first)
            } else {
                let voting = Array(days.prefix(10))
                lammah.placeTimes = voting.map { lammah.voteTimes(on: $0) }
                lammah.rememberAskedDays()
                lammah.candidateDates = voting
                lammah.clearRevote()
                lammah.dateVotes = [:]
                lammah.dateVoteClosed = nil
                lammah.stage = .dateVote
            }
        }
        if let day = lammah.confirmedDate {
            await notifyDateSet(day, lammah: lammah)
        } else {
            await notify(lammah.askedToVoteIds, kind: .voteOpen, title: "Vote on a date for \(lammah.title)",
                         body: "\(lammah.candidateDates.count) days to choose from.", lammah: lammah)
        }
    }

    /// Host: on a draw, goes with one of the tied days without a vote.
    func chooseDrawDay(_ lammahId: String, day: Date) async throws {
        let myId = me.id
        let day = BenahTime.startOfDay(day)
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.availabilityDrawDays.contains(day) else { throw LammahError.wrongStage }
            guard !lammah.hasNoWorkableTime else { throw LammahError.invalid("No time works well. Edit the free days.") }
            let leftOut = lammah.membersWithNone(of: lammah.availabilityDrawDays)
            lammah.movedOnWithoutIds = leftOut.isEmpty ? nil : leftOut
            lammah.confirmDay(day, parts: lammah.leadingParts(on: day))
        }
        await notifyDateSet(day, lammah: lammah)
    }

    // MARK: - The time (everyone is free that day, at different times)

    /// Host: the group votes on the time for the day everyone is free on.
    func startTimeVote(_ lammahId: String) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard let day = lammah.timeClashDay else { throw LammahError.wrongStage }
            guard !lammah.hasNoWorkableTime else { throw LammahError.invalid("No time works well. Edit the free days.") }
            guard lammah.canVoteOnTime else { throw LammahError.invalid("There are more options than voters. Choose one or edit the free days.") }
            let options = DayTimes(day: day, parts: lammah.timeOptions)
            lammah.rememberAskedDays()
            lammah.candidateDates = [day]
            lammah.placeTimes = [options]
            lammah.timeVoteDay = day
            lammah.timeVotes = [:]
            lammah.clearRevote()
            lammah.dateVotes = [:]
            lammah.dateVoteClosed = nil
            lammah.stage = .dateVote
        }
        await notify(lammah.askedToVoteIds, kind: .voteOpen, title: "Vote on a time for \(lammah.title)",
                     body: "The day is chosen. Pick the time you prefer.", lammah: lammah)
    }

    func voteTime(_ lammahId: String, part: DayPart) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.stage == .dateVote, !lammah.isDateVoteClosed, lammah.timeVoteDay != nil else {
                throw LammahError.wrongStage
            }
            guard lammah.memberIds.contains(myId) else { throw LammahError.invalid("Accept the invitation first") }
            guard lammah.votesOnDate(myId) else { throw LammahError.invalid("You offered this day, so your group votes on the time") }
            guard lammah.timeOptions.contains(part) else { throw LammahError.invalid("That time isn't one of the options") }
            guard !lammah.skipped.contains(myId) else {
                throw LammahError.invalid("You chose Not sure yet, so you're waiting for the result")
            }
            guard !lammah.wouldCauseTimeTie(myId, voting: part) else {
                throw LammahError.invalid("You can't cause a tie. Please choose another option.")
            }
            var votes = lammah.timeVotes ?? [:]
            votes[myId] = part.rawValue
            lammah.timeVotes = votes
            lammah.settleDateVote()
        }
        if let day = lammah.confirmedDate, lammah.stage != .dateVote {
            await notifyDateSet(day, lammah: lammah)
        } else if !lammah.timeVoteTie.isEmpty {
            await notify([lammah.hostId], kind: .voteResults, title: "It's a tie in \(lammah.title)",
                         body: "The times have the same votes. Choose one.", lammah: lammah)
        }
    }

    /// Host: picks the time without (or instead of finishing) a vote.
    func chooseTime(_ lammahId: String, part: DayPart) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard let day = lammah.timeVoteDay ?? lammah.timeClashDay else { throw LammahError.wrongStage }
            guard !lammah.hasNoWorkableTime else { throw LammahError.invalid("No time works well. Edit the free days.") }
            guard lammah.timeOptions.contains(part) else { throw LammahError.invalid("That time isn't one of the options") }
            if lammah.timeVoteDay != nil, !lammah.timeVoteTie.isEmpty, !lammah.timeVoteTie.contains(part) {
                throw LammahError.invalid("Choose one of the tied times")
            }
            lammah.confirmDay(day, parts: [part])
            // The host was already asked to confirm a time that doesn't suit them.
            if lammah.timeDoesNotSuit(myId) { lammah.stayingIds = (lammah.stayingIds ?? []) + [myId] }
        }
        if let day = lammah.confirmedDate { await notifyDateSet(day, lammah: lammah) }
    }

    // MARK: - Moving on without waiting

    /// Host: goes on with the answers that are in, without the members who haven't answered and
    /// the people who haven't joined (they can still join later). `stage` is the step the host
    /// was looking at, so a tap that arrives late never skips people in the next step.
    func moveOnWithoutWaiting(_ lammahId: String, from stage: Lammah.Stage) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == stage else { throw LammahError.wrongStage }
            switch stage {
            case .collectingAvailability:
                guard !lammah.waitingForAvailability.contains(myId) else {
                    throw LammahError.invalid("Share your free days first")
                }
            case .dateVote:
                guard !lammah.isDateVoteClosed else { throw LammahError.wrongStage }
                guard !lammah.waitingForDateVote.contains(myId) else { throw LammahError.invalid("Add your vote first") }
            case .venueVote:
                guard lammah.isVenueVoteOpen else { throw LammahError.wrongStage }
                guard !lammah.waitingForVenueVote.contains(myId) else { throw LammahError.invalid("Add your vote first") }
            case .confirmed, .completed:
                throw LammahError.wrongStage
            }
            lammah.moveOnWithoutWaiting()
        }
        // Nothing settled (a tie, or no day that works): the host is asked on the page.
        guard lammah.stage != stage else { return }
        if stage == .venueVote, let place = lammah.confirmedVenue {
            await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is confirmed",
                         body: "\(lammah.confirmedWhenText ?? "Date set") at \(place.name).", lammah: lammah)
        } else if let day = lammah.confirmedDate {
            await notifyDateSet(day, lammah: lammah)
        }
    }

    // MARK: - The host adds days

    /// Host: adds days to the ones offered and takes others off. Other answers stay. Members
    /// are asked to look at new days, and told if a day they picked was removed.
    func updateDays(_ lammahId: String, adding: [DayTimes], removing: [Date]) async throws {
        let myId = me.id
        let before = try await store.get(Lammah.self, at: path(lammahId))
        let gone = Set(removing.map(BenahTime.startOfDay))
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .collectingAvailability else { throw LammahError.wrongStage }
            lammah.removeDays(Array(gone))
            let existing = Set(lammah.candidateDates.map(BenahTime.startOfDay))
            let new = adding.filter {
                BenahTime.startOfDay($0.day) >= BenahTime.today && !existing.contains(BenahTime.startOfDay($0.day))
            }
            lammah.addDays(new)
            guard lammah.candidateDates.contains(where: { BenahTime.startOfDay($0) >= BenahTime.today }) else {
                throw LammahError.invalid("Keep at least one day")
            }
        }
        // Who had picked a removed day, read before it was taken off.
        let affected = (before?.memberIds ?? []).filter { id in
            id != myId && (before?.availability[id] ?? []).contains { gone.contains(BenahTime.startOfDay($0.day)) }
        }
        if !adding.isEmpty {
            await notify(lammah.memberIds, kind: .reminder, title: "\(me.firstName) added more free dates",
                         body: "Look at the new days for \(lammah.title) and add the ones you're free.",
                         lammah: lammah, reminder: .availability)
        } else if !affected.isEmpty {
            await notify(affected, kind: .reminder, title: "\(me.firstName) removed a day you picked",
                         body: "Check your free days for \(lammah.title).", lammah: lammah, reminder: .availability)
        }
    }

    /// Host: adds or removes days. While free days are being collected, everyone picks again
    /// (a vote only follows a tie). During a vote, the vote starts again with the new days.
    func editDates(_ lammahId: String, days: [DayTimes]) async throws {
        let myId = me.id
        let new = days.map { DayTimes(day: BenahTime.startOfDay($0.day), parts: $0.parts.sorted()) }
            .filter { $0.day >= BenahTime.today && !$0.parts.isEmpty }
            .sorted { $0.day < $1.day }
        guard (1...10).contains(new.count) else { throw LammahError.invalid("Pick 1 to 10 days") }
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .collectingAvailability || lammah.stage == .dateVote else { throw LammahError.wrongStage }
            // Days asked about before stay remembered, with what people said about them.
            let collecting = lammah.stage == .collectingAvailability
            // A vote needs something to choose between.
            guard collecting || new.count >= 2 else { throw LammahError.invalid("Pick 2 to 10 days to vote on") }
            lammah.askedDates = collecting
                ? Array(Set(lammah.allAskedDates.map(BenahTime.startOfDay) + new.map(\.day))).sorted()
                : lammah.allAskedDates
            lammah.candidateDates = new.map(\.day)
            lammah.placeTimes = new
            lammah.unavailableIds = nil
            lammah.skippedIds = nil
            lammah.addedDays = nil
            lammah.timeVoteDay = nil
            lammah.timeVotes = nil
            lammah.staleAvailabilityIds = collecting ? lammah.memberIds : nil
            // A place-first host is free on the days they offer, so isn't asked again.
            if lammah.approach == .placeFirst {
                lammah.availability[lammah.hostId] = new
                lammah.staleAvailabilityIds?.removeAll { $0 == lammah.hostId }
            }
            lammah.stayingIds = nil
            lammah.movedOnWithoutIds = nil
            lammah.clearRevote()
            lammah.dateVotes = [:]
            lammah.dateVoteClosed = nil
            if !collecting { lammah.stage = .dateVote }
        }
        if lammah.stage == .collectingAvailability {
            await notify(lammah.memberIds, kind: .reminder, title: "The dates changed for \(lammah.title)",
                         body: "Pick the days you're free again.", lammah: lammah, reminder: .availability)
        } else {
            await notify(lammah.memberIds, kind: .voteOpen, title: "The dates changed for \(lammah.title)",
                         body: "Vote again: \(new.count) days to choose from.", lammah: lammah)
        }
    }

    // MARK: - L4 · Open (or reopen) the date vote

    /// Host: members vote on these days. Used the first time and for "Pick new dates"
    /// (old votes are cleared; the screen carries over the days to keep).
    func startDateVote(_ lammahId: String, options: [Date], times: [DayTimes] = []) async throws {
        let myId = me.id
        let days = Array(Set(options.map(BenahTime.startOfDay))).sorted()
        guard days.count >= 1 else { throw LammahError.invalid("Pick at least one day to vote on") }
        guard days.count <= 10 else { throw LammahError.invalid("Pick 10 days or fewer") }
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .collectingAvailability || lammah.stage == .dateVote else { throw LammahError.wrongStage }
            guard lammah.stage == .dateVote || lammah.waitingForAvailabilityIncludingInvited.isEmpty else {
                throw LammahError.invalid("Wait until everyone has shared their days")
            }
            lammah.stage = .dateVote
            lammah.rememberAskedDays()
            lammah.candidateDates = days
            if !times.isEmpty { lammah.placeTimes = times.sorted { $0.day < $1.day } }
            lammah.clearRevote()
            lammah.dateVotes = [:]
            lammah.timeVoteDay = nil
            lammah.timeVotes = nil
            lammah.dateVoteClosed = nil
        }
        await notify(lammah.askedToVoteIds, kind: .voteOpen, title: "Vote on a date for \(lammah.title)",
                     body: "\(days.count) \(days.count == 1 ? "day" : "days") to choose from.", lammah: lammah)
    }

    // MARK: - L5 · Vote

    func voteDate(_ lammahId: String, day: Date) async throws {
        let myId = me.id
        let day = BenahTime.startOfDay(day)
        let lammah = try await change(lammahId) { lammah in
            guard lammah.stage == .dateVote, !lammah.isDateVoteClosed else { throw LammahError.wrongStage }
            guard lammah.memberIds.contains(myId) else { throw LammahError.invalid("Accept the invitation first") }
            guard lammah.candidateDates.map(BenahTime.startOfDay).contains(day) else {
                throw LammahError.invalid("That day isn't one of the options")
            }
            guard !lammah.skipped.contains(myId) else {
                throw LammahError.invalid("You chose Not sure yet, so you're waiting for the result")
            }
            guard !lammah.wouldCauseTie(myId, voting: day) else {
                throw LammahError.invalid("You can't cause a tie. Please choose another option.")
            }
            if !lammah.pendingRevoteIds.isEmpty {
                guard lammah.needsRevote(myId) else { throw LammahError.invalid("Waiting for others to choose again") }
                guard (lammah.revoteDays ?? []).map(BenahTime.startOfDay).contains(day) else {
                    throw LammahError.invalid("Choose one of the tied days")
                }
                lammah.revoteIds?.removeAll { $0 == myId }
            }
            lammah.dateVotes[myId] = day
            // Everyone has voted: the vote closes by itself and a clear winner is confirmed.
            lammah.settleDateVote()
        }
        if let day = lammah.confirmedDate, lammah.stage != .dateVote {
            let next = lammah.stage == .venueVote ? "Next: choose where to meet." : "See the plan."
            await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is on \(day.lammahShortDay)",
                         body: next, lammah: lammah)
        } else if !lammah.dateVoteTieDays.isEmpty {
            // Tied: only the host is told, because only the host chooses.
            let days = lammah.dateVoteTieDays.map { lammah.dayAndTime($0) }.joined(separator: " and ")
            await notify([lammah.hostId], kind: .voteResults, title: "It's a tie in \(lammah.title)",
                         body: "\(days) have the same votes. Choose one.", lammah: lammah)
        }
    }

    // MARK: - L6 · A tie

    /// Host: picks one of the tied days. The host's choice is final, even if not everyone can make it.
    func chooseTiedDay(_ lammahId: String, day: Date) async throws {
        let myId = me.id
        let day = BenahTime.startOfDay(day)
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .dateVote,
                  lammah.dateVoteTieDays.map(BenahTime.startOfDay).contains(day) else { throw LammahError.wrongStage }
            lammah.confirmDay(day, parts: lammah.leadingParts(on: day))
        }
        await notifyDateSet(day, lammah: lammah)
    }

    private func notifyDateSet(_ day: Date, lammah: Lammah) async {
        await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is on \(day.lammahShortDay)",
                     body: lammah.stage == .venueVote ? "Next: choose where to meet." : "See the plan.", lammah: lammah)
    }

    // MARK: - L7 · Places

    /// The host adds a place (before the vote, or during it to break a tie). In People first,
    /// members can suggest places while the vote is open.
    func addVenue(_ lammahId: String, _ venue: Venue) async throws {
        let myId = me.id
        var added = venue
        added.suggestedBy = myId
        let newVenue = added
        let lammah = try await change(lammahId) { lammah in
            guard lammah.stage == .venueVote else { throw LammahError.wrongStage }
            let isSuggestion = lammah.hostId != myId
            if isSuggestion {
                guard lammah.approach == .dateFirst, lammah.memberIds.contains(myId) else { throw LammahError.notHost }
                guard lammah.isVenueVoteOpen else { throw LammahError.invalid("Wait for the host to open a vote") }
                guard !lammah.skipped.contains(myId) else {
                    throw LammahError.invalid("You chose Not sure yet, so you're waiting for the result")
                }
                guard lammah.venueTie.isEmpty, lammah.pendingRevoteIds.isEmpty else {
                    throw LammahError.invalid("Voting is over. The host is choosing.")
                }
            }
            guard lammah.venues.count < 8 else { throw LammahError.invalid("A Lammah can have up to 8 places") }
            lammah.venues.append(newVenue)
            // A suggestion is just one more option: votes already in stay. A place the host adds
            // during the vote is to break a tie, so everyone votes again.
            if !isSuggestion {
                lammah.clearRevote()
                if lammah.isVenueVoteOpen { lammah.venueVotes = [:]; lammah.venueSkippedIds = nil }
            }
        }
        guard lammah.isVenueVoteOpen else { return }
        let isSuggestion = lammah.hostId != myId
        await notify(lammah.askedToVoteIds.filter { $0 != myId }, kind: .voteOpen,
                     title: isSuggestion ? "\(me.firstName) suggested a location" : "A new place for \(lammah.title)",
                     body: isSuggestion ? "\(newVenue.name) is now in the vote for \(lammah.title)."
                                        : "\(newVenue.name) was added. Vote again.",
                     lammah: lammah)
    }

    /// Host removes a place (before the vote opens, or during it).
    func removeVenue(_ lammahId: String, venueId: String) async throws {
        let myId = me.id
        var affected: [String] = []
        var removed: [Venue] = []
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .venueVote else { throw LammahError.wrongStage }
            removed = lammah.venues.filter { $0.id == venueId }
            affected = lammah.removeVenueKeepingVotes(venueId)
        }
        let suggesters = await notifySuggestersOfRemoved(removed, lammah: lammah,
                                                         voteAgainIds: lammah.isVenueVoteOpen ? affected : [])
        let others = affected.filter { $0 != myId && !suggesters.contains($0) }
        if lammah.isVenueVoteOpen && !others.isEmpty {
            await notify(others, kind: .voteOpen, title: "A place was removed from \(lammah.title)",
                         body: "The place you picked is gone. Please vote again.", lammah: lammah)
        }
    }

    /// Tells each member whose suggestion the host removed. One message per person, also when
    /// they have to vote again, so they don't get two. Returns who was told.
    private func notifySuggestersOfRemoved(_ removed: [Venue], lammah: Lammah, voteAgainIds: [String]) async -> [String] {
        let suggesters = lammah.membersWhoSuggested(removed, except: me.id)
        for id in suggesters {
            let names = removed.filter { $0.suggestedBy == id }.map(\.name).formatted(.list(type: .and))
            let votesAgain = voteAgainIds.contains(id)
            await notify([id], kind: votesAgain ? .voteOpen : .general,
                         title: "Your suggestion was removed from \(lammah.title)",
                         body: "\(me.firstName) removed \(names)." + (votesAgain ? " Please vote again." : ""),
                         lammah: lammah)
        }
        return suggesters
    }

    /// Host: adds or removes places during the vote, and the vote starts again with them.
    func editVenues(_ lammahId: String, venues: [Venue]) async throws {
        let myId = me.id
        guard (1...8).contains(venues.count) else { throw LammahError.invalid("Pick 1 to 8 places") }
        var removed: [Venue] = []
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .venueVote, lammah.isVenueVoteOpen else { throw LammahError.wrongStage }
            removed = lammah.venues.filter { old in !venues.contains { $0.id == old.id } }
            lammah.venues = venues
            lammah.clearRevote()
            lammah.venueVotes = [:]
            lammah.venueSkippedIds = nil
            // One place left: it is the place, with no vote.
            if venues.count == 1 {
                lammah.confirmedVenueId = venues[0].id
                lammah.stage = .confirmed
            }
        }
        let suggesters = await notifySuggestersOfRemoved(removed, lammah: lammah,
                                                         voteAgainIds: lammah.stage == .venueVote ? lammah.askedToVoteIds : [])
        if lammah.stage == .confirmed, let place = lammah.confirmedVenue {
            await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is confirmed",
                         body: "\(lammah.confirmedWhenText ?? "Date set") at \(place.name). Add any children you're bringing.", lammah: lammah)
            return
        }
        await notify(lammah.askedToVoteIds.filter { !suggesters.contains($0) }, kind: .voteOpen, title: "The places changed for \(lammah.title)",
                     body: "Vote again: \(venues.count) places to choose from.", lammah: lammah)
    }

    /// Host, on a tie: asks those who voted for something else to choose between the tied
    /// days (or places). The vote opens again for them only.
    func askToVoteAgain(_ lammahId: String) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            switch lammah.stage {
            case .dateVote:
                let people = lammah.dateTieOutsiders
                guard !people.isEmpty else { throw LammahError.wrongStage }
                lammah.revoteDays = lammah.dateVoteTieDays
                lammah.revoteIds = people
                lammah.dateVoteClosed = nil
            case .venueVote:
                let people = lammah.venueTieOutsiders
                guard !people.isEmpty else { throw LammahError.wrongStage }
                lammah.revoteVenueIds = lammah.venueTie.map(\.id)
                lammah.revoteIds = people
            default:
                throw LammahError.wrongStage
            }
        }
        await notify(lammah.pendingRevoteIds, kind: .reminder, title: "\(me.firstName) asks you to choose again",
                     body: "There's a tie in \(lammah.title). Pick one of the tied options.",
                     lammah: lammah, reminder: .revote)
    }

    /// Host: stops waiting. The votes as they are count, and a tie is the host's again.
    func stopWaitingForRevote(_ lammahId: String) async throws {
        let myId = me.id
        _ = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            lammah.revoteIds = []
            lammah.settleDateVote()
            lammah.settleVenueVote()
        }
    }

    /// Host: members can now vote on the places.
    func openVenueVote(_ lammahId: String) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .venueVote else { throw LammahError.wrongStage }
            guard lammah.venues.count >= 2 else { throw LammahError.invalid("Add at least two places to vote on") }
            lammah.venueVoteOpen = true
            lammah.clearRevote()
            lammah.venueVotes = [:]
            lammah.venueSkippedIds = nil
        }
        await notify(lammah.askedToVoteIds, kind: .voteOpen, title: "Vote on a place for \(lammah.title)",
                     body: "\(lammah.venues.count) places to choose from, and you can suggest more.", lammah: lammah)
    }

    /// `venueId` nil = no preference: I don't vote and nobody waits for me.
    func voteVenue(_ lammahId: String, venueId: String?) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.stage == .venueVote, lammah.isVenueVoteOpen else { throw LammahError.wrongStage }
            guard lammah.memberIds.contains(myId) else { throw LammahError.invalid("Accept the invitation first") }
            guard !lammah.skipped.contains(myId) else {
                throw LammahError.invalid("You chose Not sure yet, so you're waiting for the result")
            }
            if let venueId {
                guard lammah.venues.contains(where: { $0.id == venueId }) else { throw LammahError.invalid("That place was removed") }
            }
            guard !lammah.wouldCauseVenueTie(myId, voting: venueId) else {
                throw LammahError.invalid("You can't cause a tie. Please choose another option.")
            }
            // A tie closes the vote, as with dates: it is the host's turn.
            guard lammah.venueTie.isEmpty else { throw LammahError.invalid("Voting is over. The host is choosing.") }
            if !lammah.pendingRevoteIds.isEmpty {
                guard lammah.needsRevote(myId) else { throw LammahError.invalid("Waiting for others to choose again") }
                guard venueId.map({ (lammah.revoteVenueIds ?? []).contains($0) }) ?? true else {
                    throw LammahError.invalid("Choose one of the tied places")
                }
                lammah.revoteIds?.removeAll { $0 == myId }
            }
            lammah.venueVotes[myId] = venueId
            var skipped = lammah.venueSkipped.filter { $0 != myId }
            if venueId == nil { skipped.append(myId) }
            lammah.venueSkippedIds = skipped.isEmpty ? nil : skipped
            // Everyone has voted: a clear winner is confirmed by the app.
            lammah.settleVenueVote()
        }
        if lammah.stage == .confirmed, let place = lammah.confirmedVenue {
            await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is confirmed",
                         body: "\(lammah.confirmedWhenText ?? "Date set") at \(place.name).", lammah: lammah)
            return
        }
        // Checked after every vote: once everyone has voted and places are level, the host is told.
        let tied = lammah.venueTie
        if !tied.isEmpty {
            let names = tied.map(\.name).joined(separator: " and ")
            await notify([lammah.hostId], kind: .voteResults, title: "It's a tie in \(lammah.title)",
                         body: "\(names) have the same votes. Choose one, or change the places.",
                         lammah: lammah)
        }
    }

    /// Host: this is the place. The plan is confirmed.
    func confirmVenue(_ lammahId: String, venueId: String) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .venueVote else { throw LammahError.wrongStage }
            guard lammah.venues.contains(where: { $0.id == venueId }) else { throw LammahError.invalid("That place was removed") }
            // The host only chooses when the vote is tied.
            let tied = lammah.venueTie
            guard tied.isEmpty || tied.contains(where: { $0.id == venueId }) else {
                throw LammahError.invalid("Choose one of the places with the most votes")
            }
            lammah.confirmedVenueId = venueId
            lammah.stage = .confirmed
        }
        let place = lammah.confirmedVenue?.name ?? "the place"
        await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is confirmed",
                     body: "\(lammah.confirmedWhenText ?? "Date set") at \(place). Add any children you're bringing.", lammah: lammah)
    }

    // MARK: - L8 · Attendance and costs

    /// How many children (under `childAgeLimit`) am I bringing? Everyone in the Lammah is counted as coming.
    func setChildren(_ lammahId: String, children: Int) async throws {
        let myId = me.id
        guard (0...10).contains(children) else { throw LammahError.invalid("Children can be 0 to 10") }
        try await change(lammahId) { lammah in
            guard lammah.stage == .confirmed, !lammah.isOver else { throw LammahError.wrongStage }
            guard !lammah.isFinalised || lammah.attendance?[myId] == nil else {
                throw LammahError.invalid("The host has confirmed everything, so this can't be changed now")
            }
            guard lammah.memberIds.contains(myId) else { throw LammahError.invalid("Accept the invitation first") }
            var answered = lammah.attendance ?? [:]
            answered[myId] = true
            lammah.attendance = answered
            lammah.childrenCount[myId] = children
        }
    }

    /// Host: the price of the confirmed place and the extras. Pass `venueCost: nil` for a free place.
    func saveCosts(_ lammahId: String, venueCost: VenueCost?, optionalCosts: [CostItem]) async throws {
        let myId = me.id
        var oldAgeLimit = 0
        let lammah = try await change(lammahId) { lammah in
            oldAgeLimit = lammah.childAgeLimit
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .confirmed else { throw LammahError.wrongStage }
            guard optionalCosts.count <= 12 else { throw LammahError.invalid("Up to 12 extra costs") }
            if let index = lammah.venues.firstIndex(where: { $0.id == lammah.confirmedVenueId }) {
                lammah.venues[index].cost = venueCost
            } else if venueCost != nil {
                throw LammahError.invalid("Confirm the place first")
            }
            lammah.optionalCosts = optionalCosts
            lammah.costsSetUpAt = .now
        }
        // Their number of children was for the old age, so it may be wrong now.
        guard lammah.childAgeLimit != oldAgeLimit, !lammah.isFinalised else { return }
        await notify(lammah.memberIds.filter { lammah.attendance?[$0] != nil }, kind: .general,
                     title: "The children's age changed for \(lammah.title)",
                     body: "Only children under \(lammah.childAgeLimit) count now. Check how many you're bringing.",
                     lammah: lammah)
    }

    /// Opt in or out of an extra cost that only some people pay.
    func optIn(_ lammahId: String, costId: String, _ isIn: Bool) async throws {
        let myId = me.id
        try await change(lammahId) { lammah in
            guard let index = lammah.optionalCosts.firstIndex(where: { $0.id == costId }) else { return }
            var item = lammah.optionalCosts[index]
            item.optedIn.removeAll { $0 == myId }
            if isIn && !item.isShared { item.optedIn.append(myId) }
            lammah.optionalCosts[index] = item
        }
    }

    // MARK: - L9 · Confirm everything

    /// Host: everyone has answered about children, so the plan is fully confirmed. With
    /// `withoutWaiting` the host goes on although some haven't (they count as no children, and
    /// can still answer later). Attendance is fixed from here and each person sees their share of
    /// the costs. (The Lammah only counts as completed once its date and time are over: see Lammah.isOver.)
    func confirmEverything(_ lammahId: String, withoutWaiting: Bool = false) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .confirmed, !lammah.isOver else { throw LammahError.wrongStage }
            guard !lammah.isFinalised else { return }
            guard withoutWaiting || lammah.everyoneAnsweredAttendance else {
                throw LammahError.invalid("Wait until everyone has answered about children")
            }
            lammah.finalisedAt = .now
        }
        await notify(lammah.memberIds, kind: .planConfirmed, title: "\(lammah.title) is fully confirmed",
                     body: lammah.hasCosts ? "Everything is set. Open it to see the costs."
                                           : "Everything is set. See you there.",
                     lammah: lammah)
    }

    // MARK: - L9 · Finish

    func complete(_ lammahId: String) async throws {
        let myId = me.id
        let lammah = try await change(lammahId) { lammah in
            guard lammah.hostId == myId else { throw LammahError.notHost }
            guard lammah.stage == .confirmed else { throw LammahError.wrongStage }
            lammah.stage = .completed
        }
        await notify(lammah.memberIds, kind: .general, title: "\(lammah.title) is complete",
                     body: "Thanks for coming.", lammah: lammah)
    }
}
