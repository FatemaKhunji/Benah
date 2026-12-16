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

    @State private var showInvite = false
    @State private var confirmLeave = false
    @State private var confirmDecline = false
    @State private var busy = false
    @State private var showEdit = false
    @State private var showChooseTurn = false
    @State private var showDateEdit = false
    @State private var memberToRemove: String?
    @State private var showAgreement = false
    @State private var confirmDelete = false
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
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaTitle(title: jamiya.name,
                            subtitle: isHost ? nil : "Hosted by \(hostName)",
                            badge: "Waiting to start", badgeTone: .warning)

                if isInvited {
                    invitationCard
                } else {
                    startNotice
                    detailsCard
                    joinCodeCard
                    membersCard
                    // Swap requests before the start (asked from Choose your turn).
                    SwapBanners(jamiya: jamiya, swaps: swaps, myId: myId)
                    outgoingSwapCard
                    if !isHost {
                        turnCard
                        leaveCard
                    }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            if isHost && hostHasAction { hostBar }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isHost {
                    Menu {
                        Button { showEdit = true } label: { Label("Edit details", systemImage: "pencil") }
                        if myTurn != nil {
                            Button { showChooseTurn = true } label: {
                                Label("Change my turn", systemImage: "arrow.left.arrow.right")
                            }
                        }
                        // Invite and Share are already on the screen (button + join code card).
                        Divider()
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete Jam'iya", systemImage: "trash")
                        }
                    } label: {
                        BenahIconView(.more, size: 18)
                    }
                    .accessibilityLabel("More options")
                } else {
                    GroupMenu(groupId: jamiya.id, groupName: jamiya.name,
                              shareText: shareText,
                              onLeave: { await leave() },
                              module: .jamiya)
                }
            }
        }
        .sheet(isPresented: $showInvite) {
            InvitePeopleView(jamiya: jamiya)
        }
        .navigationDestination(isPresented: $showChooseTurn) {
            ChooseTurnView(jamiyaId: jamiya.id)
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
        .alert("Leave \(jamiya.name)?", isPresented: $confirmLeave) {
            Button("Leave", role: .destructive) { Task { await leave() } }
            Button("Stay", role: .cancel) {}
        } message: {
            Text("\(hostName) will be notified. Any turn you chose becomes free again.")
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
        .alert("Decline the invitation?", isPresented: $confirmDecline) {
            Button("Decline", role: .destructive) { Task { await declineInvitation() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(hostName) will be notified.")
        }
    }

    // MARK: - Invited

    private var invitationCard: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack(spacing: Space.s12) {
                AvatarView(initials: hostName.initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(hostName) invited you").benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    if !jamiya.description.isEmpty {
                        Text(jamiya.description).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                }
            }
            Divider()
            InfoRow(label: "Monthly contribution", value: jamiya.monthlyContribution.formatted())
            InfoRow(label: "Contributing members", value: "\(jamiya.memberCount)")
            InfoRow(label: "Expected payout per turn", value: jamiya.payout.formatted())
            InfoRow(label: "Frequency", value: "Monthly")
            Button("Accept invitation") {
                // Terms are agreed once per account (create or join).
                if session.hasAcceptedTerms { Task { await acceptInvitation() } } else { showAgreement = true }
            }
                .buttonStyle(.benah(.primary))
                .disabled(busy)
            Button("Decline") { confirmDecline = true }
                .buttonStyle(.benah(.tertiary))
                .disabled(busy)
        }
        .benahCard()
    }

    // MARK: - Details (this is the review: everything can change until the start)

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Details").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if isHost {
                    Button("Edit") { showEdit = true }
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                        .accessibilityLabel("Edit details")
                }
            }
            if !jamiya.description.isEmpty {
                Text(jamiya.description).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
            InfoRow(label: "Monthly contribution", value: jamiya.monthlyContribution.formatted())
            InfoRow(label: "Payout per turn", value: jamiya.payout.formatted())
            InfoRow(label: "Members", value: "\(jamiya.memberCount)")
            InfoRow(label: "Runs for", value: "\(jamiya.memberCount) months")
            InfoRow(label: "Start date", value: startDateText)
            InfoRow(label: "Payment day", value: "Day \(jamiya.paymentDayOfMonth) of each month")
        }
        .benahCard()
    }

    private var startDateText: String {
        guard jamiya.startDate != nil else { return "Not set yet" }
        let days = jamiya.daysUntilStart()
        let when = days <= 0 ? "today" : (days == 1 ? "tomorrow" : "in \(days) days")
        return "\(jamiya.firstPayoutDate.benahShortDay) · \(when)"
    }

    // MARK: - Join code

    /// One slim row: code, copy, share. Anyone with the code joins straight away.
    private var joinCodeCard: some View {
        HStack(spacing: Space.s12) {
            BenahIconView(.link, size: 18).foregroundStyle(Color.benah.textSecondary)
            VStack(alignment: .leading, spacing: 0) {
                Text("Join code").benahFont(.caption).foregroundStyle(Color.benah.textTertiary)
                Text(jamiya.joinCode)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .foregroundStyle(Color.benah.textPrimary)
                    .textSelection(.enabled)
            }
            Spacer()
            Button {
                UIPasteboard.general.string = jamiya.joinCode
                toasts.show("Join code copied", tone: .info, reduceMotion: reduceMotion)
            } label: {
                BenahIconView(.copy, size: 16)
                    .foregroundStyle(Color.benah.textPrimary)
                    .frame(width: 36, height: 36)
                    .overlay(Circle().strokeBorder(Color.benah.borderStrong, lineWidth: 1))
            }
            .accessibilityLabel("Copy join code")
            ShareLink(item: shareText) {
                BenahIconView(.share, size: 16)
                    .foregroundStyle(Color.benah.textPrimary)
                    .frame(width: 36, height: 36)
                    .overlay(Circle().strokeBorder(Color.benah.borderStrong, lineWidth: 1))
            }
            .accessibilityLabel("Share join code")
        }
        .padding(.horizontal, Space.s12)
        .padding(.vertical, Space.s8)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Color.benah.borderDefault, lineWidth: 1)
        }
    }

    // MARK: - Members

    private var membersCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Members").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                Text("\(jamiya.joinedIds.count) of \(jamiya.memberCount) joined")
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.jamiya)
            }
            ForEach(jamiya.memberIds, id: \.self) { uid in
                SwipeActionsRow(actions: swipeActions(for: uid)) {
                    MemberRow(name: names.name(uid), detail: memberDetail(uid),
                              badge: memberBadge(uid).text, badgeTone: memberBadge(uid).tone,
                              onRemind: canRemind(uid) ? { Task { await remindInvitee(uid) } } : nil)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        // My own row: tap to change my turn (until the Jam'iya starts).
                        .onTapGesture { if uid == myId && myTurn != nil { showChooseTurn = true } }
                        .accessibilityHint(uid == myId && myTurn != nil ? "Change your turn" : "")
                }
            }
            if isHost && jamiya.memberIds.count > 1 {
                Text(jamiya.invited.isEmpty ? "Swipe left on a member to remove them."
                                            : "Tap the bell to remind someone · swipe left to remove.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textTertiary)
            }
            if jamiya.openPlaces > 0 {
                if isHost {
                    Button { showInvite = true } label: { addPeopleRow }
                        .buttonStyle(.plain)
                } else {
                    addPeopleRow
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
            VStack(alignment: .leading, spacing: 2) {
                Text(isHost ? "Add people" : "Open places")
                    .benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text("\(jamiya.openPlaces) open place\(jamiya.openPlaces == 1 ? "" : "s")")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    /// Host only: invited people can be reminded; anyone but the host can be removed.
    private func swipeActions(for uid: String) -> [SwipeAction] {
        guard isHost, uid != myId else { return [] }
        var actions: [SwipeAction] = []
        if jamiya.invited.contains(uid) {
            actions.append(SwipeAction(title: "Remind", icon: .bell, tint: Color.benah.warning) {
                Task { await remindInvitee(uid) }
            })
        }
        actions.append(SwipeAction(title: "Remove", icon: .trash, tint: Color.benah.danger) {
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

    private func memberDetail(_ uid: String) -> String {
        if uid == myId { return isHost ? "You · Host" : "You" }
        if uid == jamiya.hostId { return "Host" }
        if jamiya.invited.contains(uid) { return "" } // the "Invited" badge says it
        return "Joined"
    }

    private func memberBadge(_ uid: String) -> (text: String, tone: BadgeTone) {
        if jamiya.invited.contains(uid) { return ("Invited", .neutral) }
        if let turn = jamiya.turns[uid] { return ("Turn \(turn)", .jamiya) }
        return ("No turn yet", .neutral)
    }

    // MARK: - My swap request

    @ViewBuilder
    private var outgoingSwapCard: some View {
        if let request = swaps.first(where: { $0.fromUserId == myId && $0.isStillValid(in: jamiya) }),
           let to = request.toUserIds.first, let from = request.fromRound, let toRound = request.toRound {
            HStack(spacing: Space.s12) {
                BenahIconView(.swap, size: 20)
                    .foregroundStyle(Color.benah.jamiya)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Swap request sent to \(names.firstName(to))")
                        .benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text("Your turn \(from) for their turn \(toRound) · waiting for an answer")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                Button("Cancel") { Task { await cancelSwap(request) } }
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.danger)
                    .accessibilityLabel("Cancel swap request")
            }
            .benahCard()
        }
    }

    private func cancelSwap(_ request: SwapRequest) async {
        guard let service else { return }
        do {
            try await service.cancel(request, in: jamiya.id)
            toasts.show("Swap request cancelled. Both turns stay the same.", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func listenSwaps() async {
        guard let service else { return }
        do {
            for try await items in service.watchSwaps(jamiya.id) { swaps = items }
        } catch {}
    }

    // MARK: - Member: turn & leave

    private var turnCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Turns chosen: \(jamiya.chosenTurnCount) of \(jamiya.memberCount)")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.jamiya)
            if let myTurn {
                Text("Your turn: \(jamiya.roundText(myTurn)). You can change it until the Jam'iya starts.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            } else if !jamiya.freeTurns.isEmpty {
                Text("Turns \(jamiya.freeTurns.map(String.init).joined(separator: ", ")) are still free.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            NavigationLink(myTurn == nil ? "Choose your turn" : "Change my turn") {
                ChooseTurnView(jamiyaId: jamiya.id)
            }
            .buttonStyle(.benah(myTurn == nil ? .primary : .secondary))
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private var leaveCard: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Changed your mind?").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
            Text("You can leave any time before the Jam'iya starts.")
                .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            Button("Leave \(jamiya.name)") { confirmLeave = true }
                .buttonStyle(.benah(.destructive))
                .disabled(busy)
        }
        .padding(.top, Space.s8)
    }

    // MARK: - Start notice (it starts by itself on the start date)

    @ViewBuilder
    private var startNotice: some View {
        let date = jamiya.firstPayoutDate.benahShortDay
        let missing = jamiya.memberCount - jamiya.joinedIds.count
        if jamiya.everyoneJoined {
            NoticeCard(icon: .check, title: "Everyone's in · starts automatically on \(date)",
                       message: jamiya.freeTurns.isEmpty ? nil
                           : "Anyone without a turn by then gets a free one at random.",
                       tone: .success)
        } else if let start = jamiya.startDate, BenahTime.startOfDay(start) <= BenahTime.startOfDay(.now) {
            let isToday = BenahTime.startOfDay(start) == BenahTime.startOfDay(.now)
            VStack(alignment: .leading, spacing: Space.s8) {
                NoticeCard(icon: .alert,
                           title: isToday ? "It can't start today" : "The start date has passed",
                           message: isHost
                               ? "\(missing) place\(missing == 1 ? " is" : "s are") still open. Pick a new start date, invite people, or lower the number of members."
                               : "Waiting for \(missing) more member\(missing == 1 ? "" : "s"). \(hostName) will pick a new date.",
                           tone: .warning)
                if isHost {
                    Button("Pick a new start date") { showDateEdit = true }
                        .buttonStyle(.benah(.secondary))
                }
            }
        }
    }

    // MARK: - Host bottom bar

    private var hostHasAction: Bool { myTurn == nil || jamiya.openPlaces > 0 }

    @ViewBuilder
    private var hostBar: some View {
        BottomActionBar {
            if myTurn == nil {
                NavigationLink("Choose your turn") { ChooseTurnView(jamiyaId: jamiya.id) }
                    .buttonStyle(.benah(.primary))
            } else {
                Button("Invite people") { showInvite = true }
                    .buttonStyle(.benah(.primary))
            }
        }
    }

    private var shareText: String {
        "Join my Jam'iya \"\(jamiya.name)\" on Benah: download the app, tap Join with a code on Home and enter \(jamiya.joinCode)"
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
        guard let service else { return }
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

/// "Step 4 of 4 ··· Invite" with four bars (create flow and host waiting room).
struct StepProgressHeader: View {
    let step: Int
    let total: Int
    let label: String

    var body: some View {
        VStack(spacing: Space.s8) {
            HStack {
                Text("Step \(step) of \(total)").benahFont(.labelM).foregroundStyle(Color.benah.jamiya)
                Spacer()
                Text(label).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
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
        .accessibilityLabel("Step \(step) of \(total), \(label)")
    }
}
