// WaitingRoomView.swift
// Figma: WaitingHost_FatimaAlrafaei_202406461, Waiting-TurnConfirmedHost, ReadyToStartHostNotification,
//        OfficeCircle-WaitingParticipant, LeaveBeforeStart, LeftJamiya, FamilyCircle-WaitingYousifParticipant
// Tasks: J3 · Invite & host waiting room, J6 · Member waiting & leave
//
// Before a Jam'iya starts. The host shares the join code, invites people, answers
// starts it once every turn is taken. Members choose a turn or leave.
// Someone who was invited sees the same page, only to read, with Decline and Accept at the bottom.

import SwiftUI
import UIKit

struct WaitingRoomView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var showInvite = false
    @State private var busy = false
    @State private var showEdit = false
    @State private var showRules = false
    @State private var calendarAdder = CalendarAdder()
    @State private var showChooseTurn = false
    @State private var showDateEdit = false
    @State private var memberToRemove: String?
    @State private var showAgreement = false
    @State private var confirmDecline = false
    @State private var confirmDelete = false
    /// The host can report a problem too, like in every other group (29 Dec, Sarah).
    @State private var showReport = false
    /// Members a reminder is being sent to right now (no double taps).
    @State private var reminding: Set<String> = []
    /// When each invited person was last reminded: "Reminded" until it can be sent again.
    @State private var remindedAt: [String: Date] = [:]
    /// The member whose buttons show.
    @State private var openRow: String?
    /// Swap requests (shown before the start too: asked from Choose your turn).
    @State private var swaps: [SwapRequest] = []

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { jamiya.isHost(myId) }
    private var isInvited: Bool { myId.map { jamiya.invited.contains($0) } ?? false }
    private var myTurn: Int? { myId.flatMap { jamiya.turns[$0] } }
    private var hostName: String { names.name(jamiya.hostId) }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }

    var body: some View {
        room.safeAreaInset(edge: .bottom) {
            if isInvited { invitationBar }
            // Anyone without a turn yet: one clear button to pick it.
            if !isInvited && myTurn == nil { chooseTurnBar.walletPageDetails(jamiya.id) }
        }
        .toolbar {
            JamiyaBarTitle(jamiya: jamiya, myId: myId)
            if !isInvited {
                ToolbarItem(placement: .topBarTrailing) {
                    JamiyaTurnsButton(hasSwap: swaps.needsMe(myId, in: jamiya),
                                      hint: myTurn == nil ? "Choose your turn" : "Change your turn or ask for a swap") { showChooseTurn = true }
                }
                // Two round buttons, not one wide one.
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if isHost {
                    Menu {
                        // Turns is next to this menu, Share is with the join code, and Invite is under the members.
                        // Until someone else is invited or in.
                        if jamiya.canEditDetails {
                            Button { showEdit = true } label: { Label("Edit details", systemImage: "pencil") }
                                .needsConnection()
                        }
                        // The dates can still change until it starts.
                        CalendarMenuItem(choices: [], adder: calendarAdder, toasts: toasts)
                        Button { showRules = true } label: { Label("Jam'iya rules", systemImage: "list.bullet.clipboard") }
                        MuteMenuItem(groupId: jamiya.id, groupName: jamiya.name, session: session, toasts: toasts)
                        Divider()
                        ReportProblemMenuItem(isPresented: $showReport)
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete Jam'iya", systemImage: "trash")
                        }
                    } label: {
                        BenahIconView(.more, size: 18)
                    }
                    .accessibilityLabel("More options")
                } else {
                    GroupMenu(groupId: jamiya.id, groupName: jamiya.name,
                              onLeave: { await leave() },
                              module: .jamiya, calendar: isInvited ? nil : [], showsJamiyaRules: true,
                              memberIds: jamiya.memberIds)
                }
            }
        }
        .sheet(isPresented: $showRules) { GroupRulesSheet(module: .jamiya) }
        .sheet(isPresented: $showInvite) {
            InvitePeopleView(jamiya: jamiya)
        }
        .sheet(isPresented: $showReport) {
            ReportProblemView(groupId: jamiya.id, groupName: jamiya.name, module: .jamiya,
                              memberIds: jamiya.memberIds)
        }
        .navigationDestination(isPresented: $showChooseTurn) {
            ChooseTurnView(jamiyaId: jamiya.id)
        }
        // Opened from a swap notification: go straight to Turns & swaps.
        .onChange(of: NotificationRouter.shared.pendingTurnsJamiyaId, initial: true) { _, id in
            guard id == jamiya.id else { return }
            NotificationRouter.shared.pendingTurnsJamiyaId = nil
            showChooseTurn = true
        }
        .fullScreenCover(isPresented: $showEdit) {
            CreateJamiyaFlow(editing: jamiya)
        }
        .fullScreenCover(isPresented: $showDateEdit) {
            CreateJamiyaFlow(editing: jamiya, startStep: 3)
        }
        // Host: a phone notification the day after the start date if it couldn't start.
        .task(id: "\(jamiya.startDate?.timeIntervalSince1970 ?? 0)-\(jamiya.joinedIds.count)-\(jamiya.memberCount)") {
            if isHost { await JamiyaReminders.scheduleStartCheck(for: jamiya) }
        }
        .alert("Remove \(memberToRemove.map { names.name($0) } ?? "this member")?",
               isPresented: Binding(get: { memberToRemove != nil }, set: { if !$0 { memberToRemove = nil } })) {
            Button("Remove", role: .destructive) {
                if let uid = memberToRemove { Task { await remove(uid) } }
            }
            Button("Cancel", role: .cancel) { memberToRemove = nil }
        } message: {
            Text("Their place and turn become free again. They'll be notified.")
        }
        .sheet(isPresented: $showAgreement) {
            GroupTermsSheet(module: .jamiya, purpose: .join) { Task { await acceptInvitation() } }
        }
        .alert("Decline the invitation?", isPresented: $confirmDecline) {
            Button("Decline", role: .destructive) { Task { await declineInvitation() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(hostName) will be notified.")
        }
        .alert("Delete \(jamiya.name)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await deleteJamiya() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Every member will be told it was cancelled. This can't be undone.")
        }
        .task(id: jamiya.id) { await listenSwaps() }
        .task(id: "\(jamiya.invited.sorted())\(remindedAt.count)") { await followReminders() }
    }

    private var room: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaPageCard(jamiya: jamiya, myId: myId).jamiyaPageCard(jamiya.id)
                VStack(alignment: .leading, spacing: Space.s16) {
                    startNotice
                    if !jamiya.description.isEmpty {
                        Text(jamiya.description).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                    }
                    if !isInvited { JoinCodeRow(code: jamiya.joinCode, color: Color.benah.jamiya, shareText: shareText) }
                    membersCard
                }
                .walletPageDetails(jamiya.id)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
            .closesOpenRow($openRow)
        }
        .closesOpenRowOnScroll($openRow)
    }

    // MARK: - Members

    private var membersCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            ForEach(jamiya.memberIds, id: \.self) { uid in
                SwipeButtonsRow(id: uid, actions: swipeActions(for: uid), openId: $openRow) {
                    let state = memberMark(uid)
                    MarkRow(name: names.name(uid), avatarName: names.name(uid), detail: memberDetail(uid), note: state.note,
                            mark: state.mark, spoken: [memberDetail(uid), state.spoken].compactMap(\.self).joined(separator: ", "),
                            // My own row: tap to change my turn (until the Jam'iya starts).
                            keepsArrowSpace: myTurn != nil, hint: "Change your turn",
                            open: uid == myId && myTurn != nil && Connectivity.shared.isOnline ? { showChooseTurn = true } : nil)
                        .padding(.vertical, 2)
                }
            }
            // Everyone who has joined can add people. Removing and reminding stay with the host.
            if jamiya.openPlaces > 0 && !isInvited {
                // A restricted member can't add people; a restricted host still runs their own.
                let cantAdd = session.isLimited && !isHost
                Button { showInvite = true } label: { addPeopleRow }
                    .buttonStyle(.plain)
                    .disabled(cantAdd)
                    .opacity(cantAdd ? 0.4 : 1)
                if cantAdd {
                    Text("Your account is restricted, so you can't add people for now.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                }
            }
        }
        .benahCard()
    }

    private var addPeopleRow: some View {
        HStack(spacing: Space.s12) {
            BenahIconView(.plus, size: 20)
                .foregroundStyle(Color.benah.textSecondary)
                .frame(width: 40, height: 40)
                .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("Add people")
                .benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    /// Host only: anyone but the host can be removed.
    private func swipeActions(for uid: String) -> [SwipeButton] {
        guard isHost, uid != myId else { return [] }
        var actions: [SwipeButton] = []
        if canRemind(uid) {
            let isReady = ReminderCooldown.remaining(lastSentAt: remindedAt[uid]) == nil
            actions.append(SwipeButton(.remind, title: isReady ? nil : "Reminded", symbol: isReady ? nil : "checkmark",
                                       spoken: isReady ? "Remind \(names.name(uid))" : "\(names.name(uid)) was reminded less than half an hour ago",
                                       isOn: isReady && !reminding.contains(uid)) {
                Task { await remindInvitee(uid) }
            })
        }
        actions.append(SwipeButton(.remove, spoken: "Remove \(names.name(uid))") {
            memberToRemove = uid
        })
        return actions
    }

    /// Only the host, only for someone invited who hasn't answered (gone once they accept,
    /// decline or are removed: they leave `invitedIds`).
    private func canRemind(_ uid: String) -> Bool {
        isHost && uid != myId && jamiya.invited.contains(uid)
    }

    private func remindInvitee(_ uid: String) async {
        guard let service, !reminding.contains(uid) else { return }
        reminding.insert(uid)
        defer { reminding.remove(uid) }
        let name = names.firstName(uid)
        do {
            switch try await service.remindInvitation(uid, in: jamiya.id) {
            case .sent:
                remindedAt[uid] = .now
                toasts.show("Reminder sent to \(name)", tone: .success, reduceMotion: reduceMotion)
            case .tooSoon(let lastSentAt):
                remindedAt[uid] = lastSentAt
                toasts.show(ReminderCooldown.message(name: name, lastSentAt: lastSentAt),
                            tone: .info, reduceMotion: reduceMotion)
            }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// Reminders sent before this page opened, and turns Remind on again when the time is over.
    private func followReminders() async {
        guard isHost else { return }
        for uid in jamiya.invited where remindedAt[uid] == nil {
            remindedAt[uid] = try? await session.store.get(InviteReminder.self, at: FirestorePath.inviteReminder(jamiya.id, uid))?.lastSentAt
        }
        while !Task.isCancelled, let next = remindedAt.values.compactMap({ ReminderCooldown.remaining(lastSentAt: $0) }).min() {
            try? await Task.sleep(for: .seconds(next + 1))
            guard !Task.isCancelled else { return }
            remindedAt = remindedAt.filter { ReminderCooldown.remaining(lastSentAt: $0.value) != nil }
        }
    }

    private func memberDetail(_ uid: String) -> String? {
        if uid == myId { return isHost ? "You · Host" : "You" }
        return uid == jamiya.hostId ? "Host" : nil
    }

    /// Green: joined, with the month of their turn. Yellow: joined, no turn yet. Grey clock: invited.
    private func memberMark(_ uid: String) -> (mark: RoundMark, note: String?, spoken: String) {
        if jamiya.invited.contains(uid) {
            return (RoundMark(icon: .clock, fill: Color.benah.bgSunken, sign: Color.benah.textSecondary), "Invited", "Invited")
        }
        if let turn = jamiya.turns[uid] {
            return (RoundMark(icon: .check, fill: Color.benah.success, sign: Color.benah.bgSurface), jamiya.turnMonth(turn), "Joined, round \(turn), \(jamiya.turnMonth(turn))")
        }
        let yellow = MemberPaymentMark.check
        return (RoundMark(fill: yellow.fill, sign: yellow.sign), "No turn yet", "Joined, no turn yet")
    }

    private func listenSwaps() async {
        guard let service else { return }
        do {
            for try await items in service.watchSwaps(jamiya.id) { swaps = items }
        } catch {}
    }

    // MARK: - Start notice (it starts by itself on the start date)

    @ViewBuilder
    private var startNotice: some View {
        let date = jamiya.firstPayoutDate.benahShortDay
        let missing = jamiya.memberCount - jamiya.joinedIds.count
        let open = jamiya.openPlaces
        let notStarted = open > 0 ? "\(open) place\(open == 1 ? " is" : "s are") still open."
            : "\(missing) invited \(missing == 1 ? "person hasn't" : "people haven't") joined yet."
        if jamiya.needsNewStartDate {
            VStack(alignment: .leading, spacing: Space.s8) {
                NoticeCard(icon: .calendar,
                           title: isHost ? "Pick a new start date" : "Waiting for \(hostName) to pick a new start date",
                           message: "Everyone's in, but the start date has passed.",
                           tone: .warning)
                if isHost { newDateButton }
            }
        } else if jamiya.everyoneJoined {
            NoticeCard(icon: .check, title: "Everyone's in · starts automatically on \(date)",
                       message: jamiya.freeTurns.isEmpty ? nil
                           : "Anyone without a turn by then gets a free one at random.",
                       tone: .success)
        } else if let start = jamiya.startDate, BenahTime.startOfDay(start) < BenahTime.startOfDay(.now) {
            // Not on the day itself: everyone can still join until it's over.
            VStack(alignment: .leading, spacing: Space.s8) {
                NoticeCard(icon: .alert,
                           title: "The start date has passed",
                           message: "\(notStarted) \(isHost ? "Pick a new start date." : "\(hostName) will pick a new date.")",
                           tone: .warning)
                if isHost { newDateButton }
            }
        }
    }

    private var newDateButton: some View {
        Button("Pick a new start date") { showDateEdit = true }
            .buttonStyle(.benah(.secondary))
            .needsConnection()
    }

    // MARK: - Bottom bar (only to choose a turn; changing it is under Turns)

    private var chooseTurnBar: some View {
        BottomActionBar {
            NavigationLink("Choose your turn") { ChooseTurnView(jamiyaId: jamiya.id) }
                .buttonStyle(.benah(.primary))
                .needsConnection()
        }
    }

    // MARK: - Invited: the same page, with this at the bottom

    private var invitationBar: some View {
        BottomActionBar {
            if session.isLimited {
                Text("Your account is restricted, so you can't accept invitations for now.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            } else {
                Text("After you accept, you choose your month.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            if typeSize.isAccessibilitySize {
                acceptButton
                declineButton
            } else {
                HStack(spacing: Space.s8) {
                    declineButton.frame(width: 120)
                    acceptButton
                }
            }
        }
        .multilineTextAlignment(.center)
    }

    private var declineButton: some View {
        Button("Decline") { confirmDecline = true }
            .buttonStyle(.benah(.destructive))
            .disabled(busy)
    }

    private var acceptButton: some View {
        Button("Accept") {
            // Paused for me? Say so now, not after the rule pages.
            if FeatureFlags.shared.blocks(.jamiya, .join) {
                toasts.show(PauseCheck.message(FeatureFlags.shared.status.pause(.jamiya), module: .jamiya, action: .join),
                            tone: .danger, reduceMotion: reduceMotion)
            } else if session.hasAcceptedTerms(for: .jamiya) {
                Task { await acceptInvitation() }
            } else {
                showAgreement = true // the rules are accepted once per account
            }
        }
        .buttonStyle(.benah(.primary))
        .needsConnection()
        .disabled(busy || session.isLimited)
    }

    private var shareText: String {
        "Join my Jam'iya \"\(jamiya.name)\" on Benah: download the app, open the Jam'iya tab, tap + then Join with a code, and enter \(jamiya.joinCode)"
    }

    // MARK: - Actions

    private func deleteJamiya() async {
        guard let service else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.delete(jamiya.id)
            toasts.show("\(jamiya.name) was deleted. Members have been told.", tone: .info, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func remove(_ uid: String) async {
        guard let service else { return }
        let name = names.name(uid)
        memberToRemove = nil
        busy = true
        defer { busy = false }
        do {
            try await service.removeMember(uid, from: jamiya.id)
            toasts.show("\(name) was removed", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func acceptInvitation() async {
        guard !busy, let service else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.acceptInvitation(jamiya.id)
            Task { await askForNotificationsAtMeaningfulMoment(session) }
            toasts.show("You've joined \(jamiya.name). Choose your turn when you're ready.",
                        tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func declineInvitation() async {
        guard let service else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.declineInvitation(jamiya.id)
            toasts.show("Invitation declined", tone: .info, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func leave() async {
        guard let service else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.leave(jamiya.id)
            toasts.show("You've left \(jamiya.name). \(hostName) has been notified.",
                        tone: .info, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

/// "Step 4 of 4" with four bars (create flow). The page's own title says what the step is.
struct StepProgressHeader: View {
    let step: Int
    let total: Int

    var body: some View {
        VStack(spacing: Space.s8) {
            HStack {
                Text("Step \(step) of \(total)").benahFont(.labelM).foregroundStyle(Color.benah.jamiya)
                Spacer()
            }
            HStack(spacing: 6) {
                ForEach(1...total, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? Color.benah.jamiyaSolid : Color.benah.borderDefault)
                        .frame(height: 4)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step) of \(total)")
    }
}
