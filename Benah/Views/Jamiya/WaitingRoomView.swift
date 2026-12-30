// WaitingRoomView.swift
// Figma: WaitingHost_FatimaAlrafaei_202406461, Waiting-TurnConfirmedHost, ReadyToStartHostNotification,
//        OfficeCircle-WaitingParticipant, LeaveBeforeStart, LeftJamiya, FamilyCircle-WaitingYousifParticipant
// Tasks: J3 · Invite & host waiting room, J6 · Member waiting & leave
//
// Before a Jam'iya starts. The host shares the join code, invites people, answers
// starts it once every turn is taken. Members choose a turn or leave.
// Someone who was invited sees Accept / Decline first.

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
    @State private var confirmDelete = false
    /// The host can report a problem too, like in every other group (29 Dec, Sarah).
    @State private var showReport = false
    /// Members a reminder is being sent to right now (no double taps).
    @State private var reminding: Set<String> = []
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
        Group {
            if isInvited { invitation } else { room }
        }
        .safeAreaInset(edge: .bottom) {
            // Anyone without a turn yet: one clear button to pick it.
            if !isInvited && myTurn == nil { chooseTurnBar.walletPageDetails(jamiya.id) }
        }
        .toolbar {
            // The invitation page has its own title.
            if !isInvited { JamiyaBarTitle(jamiya: jamiya, myId: myId) }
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
                        Button { showEdit = true } label: { Label("Edit details", systemImage: "pencil") }
                        // The dates can still change until it starts.
                        CalendarMenuItem(choices: [], adder: calendarAdder, toasts: toasts)
                        Button { showRules = true } label: { Label("Jam'iya rules", systemImage: "list.bullet.clipboard") }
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
        .sheet(isPresented: $showRules) { JamiyaRulesSheet() }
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
        // Host: a phone notification on the start day if places are still open.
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
            JamiyaTermsSheet(purpose: .join) { Task { await acceptInvitation() } }
        }
        .alert("Delete \(jamiya.name)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await deleteJamiya() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Every member will be told it was cancelled. This can't be undone.")
        }
        .task(id: jamiya.id) { await listenSwaps() }
    }

    private var room: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaPageCard(jamiya: jamiya, myId: myId).jamiyaPageCard(jamiya.id)
                VStack(alignment: .leading, spacing: Space.s16) {
                    startNotice
                    detailTiles
                    joinCodeRow
                    membersCard
                }
                .walletPageDetails(jamiya.id)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
    }

    // MARK: - Invited

    private var invitation: some View {
        InvitationDetailLayout(module: .jamiya, title: jamiya.name, hostName: hostName,
                               description: jamiya.description,
                               rows: [.init(icon: .banknote, text: "\(jamiya.monthlyContribution.formatted()) a month"),
                                      .init(icon: .users, text: "\(jamiya.memberCount) contributing members"),
                                      .init(icon: .calendar, text: "\(jamiya.payout.formatted()) when it's your turn"),
                                      .init(icon: .flag, text: jamiya.startDate == nil ? "No start date yet" : "Starts \(startDay)"),
                                      .init(icon: .user, text: "\(jamiya.openPlaces) of \(jamiya.memberCount) places left"),
                                      .init(icon: .clock, text: "\(jamiya.memberCount) months in total")],
                               busy: busy,
                               onDecline: { Task { await declineInvitation() } },
                               // The rules are accepted once per account.
                               onAccept: {
                                   if session.hasAcceptedTerms { Task { await acceptInvitation() } } else { showAgreement = true }
                               })
    }

    // MARK: - Details

    /// The amounts and how many joined are on the card above.
    private var detailTiles: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            if !jamiya.description.isEmpty {
                Text(jamiya.description).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
            let tiles = Group {
                tile("flag", startDay, startNote, spoken: "Start date: \(startDateText)")
                tile("calendar", "Day \(jamiya.paymentDayOfMonth)", "every month", spoken: "Payment day: day \(jamiya.paymentDayOfMonth) of each month")
                tile("hourglass", "\(jamiya.memberCount) months", "in total", spoken: "Runs for \(jamiya.memberCount) months")
            }
            if typeSize.isAccessibilitySize {
                VStack(spacing: Space.s8) { tiles }
            } else {
                HStack(spacing: Space.s8) { tiles }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tile(_ icon: String, _ value: String, _ note: String, spoken: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.benah.jamiya)
                .frame(height: 24)
            Text(value).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
            Text(note).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, Space.s8)
        .padding(.vertical, Space.s12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var startDay: String { jamiya.startDate == nil ? "No date" : jamiya.firstPayoutDate.benahShortDay }

    private var startNote: String {
        guard jamiya.startDate != nil else { return "not set yet" }
        let days = jamiya.daysUntilStart()
        if days < 0 { return "passed" } // the notice above says what now
        return days == 0 ? "starts today" : days == 1 ? "starts tomorrow" : "in \(days) days"
    }

    private var startDateText: String { jamiya.startDate == nil ? "Not set yet" : "\(startDay), \(startNote)" }

    // MARK: - Join code

    /// Tapping the code or its icon copies it, and the icon after that shares it.
    /// Anyone with the code joins straight away.
    private var joinCodeRow: some View {
        HStack(spacing: 0) {
            Button {
                UIPasteboard.general.string = jamiya.joinCode
                toasts.show("Join code copied", tone: .info, reduceMotion: reduceMotion)
            } label: {
                HStack(spacing: 0) {
                    Text("Join code").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                    Spacer(minLength: Space.s8)
                    Text(jamiya.joinCode)
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .foregroundStyle(Color.benah.textPrimary)
                    joinCodeIcon(.copy, before: 10, after: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Copy join code")
            .accessibilityValue(jamiya.joinCode.map(String.init).joined(separator: " "))
            .accessibilityAddTraits(.isButton)
            ShareLink(item: shareText) { joinCodeIcon(.share, before: 0, after: 16) }
                .accessibilityLabel("Share join code")
        }
        .buttonStyle(.plain)
        // The icons are bigger to tap than they look, without a taller card.
        .padding(.vertical, -12)
        .padding(.trailing, -16)
        .benahCard()
    }

    /// The two are close together, so each one's room to tap is mostly on its outer side.
    private func joinCodeIcon(_ icon: BenahIcon, before: CGFloat, after: CGFloat) -> some View {
        BenahIconView(icon, size: 16).foregroundStyle(Color.benah.jamiya)
            .frame(height: 44)
            .padding(.leading, before)
            .padding(.trailing, after)
            .contentShape(Rectangle())
    }

    // MARK: - Members

    private var membersCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            ForEach(jamiya.memberIds, id: \.self) { uid in
                SwipeActionsRow(actions: swipeActions(for: uid)) {
                    let state = memberMark(uid)
                    MarkRow(name: names.name(uid), avatarName: names.name(uid), detail: memberDetail(uid), note: state.note,
                            mark: state.mark, spoken: [memberDetail(uid), state.spoken].compactMap(\.self).joined(separator: ", "),
                            // My own row: tap to change my turn (until the Jam'iya starts).
                            keepsArrowSpace: myTurn != nil, hint: "Change your turn",
                            open: uid == myId && myTurn != nil ? { showChooseTurn = true } : nil)
                        .padding(.vertical, 2)
                }
            }
            // Everyone who has joined can add people. Removing and reminding stay with the host.
            if jamiya.openPlaces > 0 {
                Button { showInvite = true } label: { addPeopleRow }
                    .buttonStyle(.plain)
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
            VStack(alignment: .leading, spacing: 2) {
                Text("Add people")
                    .benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text(jamiya.placesText)
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    /// Host only: anyone but the host can be removed.
    private func swipeActions(for uid: String) -> [SwipeAction] {
        guard isHost, uid != myId else { return [] }
        // Like Messages: the bell sits where Messages puts Mute, the red trash next to it.
        var actions: [SwipeAction] = []
        if canRemind(uid) {
            actions.append(SwipeAction(title: "Remind \(names.name(uid))", icon: .bell, tint: Color.benah.jamiya) {
                Task { await remindInvitee(uid) }
            })
        }
        actions.append(SwipeAction(title: "Remove \(names.name(uid))", icon: .trash, tint: Color.benah.danger) {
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
                toasts.show("Reminder sent to \(name)", tone: .success, reduceMotion: reduceMotion)
            case .tooSoon(let lastSentAt):
                toasts.show(ReminderCooldown.message(name: name, lastSentAt: lastSentAt),
                            tone: .info, reduceMotion: reduceMotion)
            }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func memberDetail(_ uid: String) -> String? {
        if uid == myId { return isHost ? "You · Host" : "You" }
        return uid == jamiya.hostId ? "Host" : nil
    }

    /// Green: joined with a turn. Yellow: joined, no turn yet. Grey clock: invited.
    private func memberMark(_ uid: String) -> (mark: RoundMark, note: String?, spoken: String) {
        if jamiya.invited.contains(uid) {
            return (RoundMark(icon: .clock, fill: Color.benah.bgSunken, sign: Color.benah.textSecondary), nil, "Invited")
        }
        if let turn = jamiya.turns[uid] {
            return (RoundMark(icon: .check, fill: Color.benah.success, sign: Color.benah.bgSurface), "Round \(turn)", "Joined, round \(turn)")
        }
        let yellow = MemberPaymentMark.check
        return (RoundMark(fill: yellow.fill, sign: yellow.sign), nil, "Joined, no turn yet")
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
        } else if let start = jamiya.startDate, BenahTime.startOfDay(start) <= BenahTime.startOfDay(.now) {
            let isToday = BenahTime.startOfDay(start) == BenahTime.startOfDay(.now)
            VStack(alignment: .leading, spacing: Space.s8) {
                NoticeCard(icon: .alert,
                           title: isToday ? "Waiting for \(missing) more member\(missing == 1 ? "" : "s")" : "The start date has passed",
                           message: isToday
                               ? (isHost ? "It starts today if everyone joins. If not, pick a later date."
                                         : "It starts today if everyone joins. If not, \(hostName) will pick a later date.")
                               : "\(notStarted) \(isHost ? "Pick a new start date." : "\(hostName) will pick a new date.")",
                           tone: .warning)
                if isHost { newDateButton }
            }
        }
    }

    private var newDateButton: some View {
        Button("Pick a new start date") { showDateEdit = true }
            .buttonStyle(.benah(.secondary))
    }

    // MARK: - Bottom bar (only to choose a turn; changing it is under Turns)

    private var chooseTurnBar: some View {
        BottomActionBar {
            NavigationLink("Choose your turn") { ChooseTurnView(jamiyaId: jamiya.id) }
                .buttonStyle(.benah(.primary))
        }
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
