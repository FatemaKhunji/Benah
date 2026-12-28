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
                            spokenState: "Waiting to start")

                if isInvited {
                    invitationCard
                } else {
                    startNotice
                    detailsCard
                    joinCodeCard
                    membersCard
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            // Anyone without a turn yet: one clear button to pick it.
            if !isInvited && myTurn == nil { chooseTurnBar }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isHost {
                    Menu {
                        Button { showEdit = true } label: { Label("Edit details", systemImage: "pencil") }
                        Button { showChooseTurn = true } label: {
                            Label("Turns & swaps", systemImage: "arrow.left.arrow.right")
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
                              module: .jamiya,
                              onSchedule: { showChooseTurn = true }, showsJamiyaRules: true,
                              memberIds: jamiya.memberIds)
                }
            }
        }
        .sheet(isPresented: $showInvite) {
            InvitePeopleView(jamiya: jamiya)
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
                // The rules are accepted for each Jam'iya.
                showAgreement = true
            }
                .buttonStyle(.benah(.primary))
                .disabled(busy)
                .needsConnection()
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
                    Button { showEdit = true } label: {
                        Text("Edit").benahFont(.labelM).foregroundStyle(Color.benah.brandNavy).largeTapArea()
                    }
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
        guard days >= 0 else { return jamiya.firstPayoutDate.benahShortDay } // passed: the notice above says so
        let when = days == 0 ? "today" : (days == 1 ? "tomorrow" : "in \(days) days")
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
                    .largeTapArea()
            }
            .accessibilityLabel("Copy join code")
            ShareLink(item: shareText) {
                BenahIconView(.share, size: 16)
                    .foregroundStyle(Color.benah.textPrimary)
                    .frame(width: 36, height: 36)
                    .overlay(Circle().strokeBorder(Color.benah.borderStrong, lineWidth: 1))
                    .largeTapArea()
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
                              badge: memberBadge(uid).text, badgeTone: memberBadge(uid).tone)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        // My own row: tap to change my turn (until the Jam'iya starts).
                        .onTapGesture { if uid == myId && myTurn != nil { showChooseTurn = true } }
                        .accessibilityHint(uid == myId && myTurn != nil ? "Change your turn" : "")
                }
            }
            // Host only: members can't invite, and "2 of 8 joined" already shows the open places.
            if isHost && jamiya.openPlaces > 0 {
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
                Text("\(jamiya.openPlaces) open place\(jamiya.openPlaces == 1 ? "" : "s")")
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

    private func memberDetail(_ uid: String) -> String {
        if uid == myId { return isHost ? "You · Host" : "You" }
        if uid == jamiya.hostId { return "Host" }
        if jamiya.invited.contains(uid) { return "" } // the "Invited" badge says it
        return "Joined"
    }

    private func memberBadge(_ uid: String) -> (text: String, tone: BadgeTone) {
        if jamiya.invited.contains(uid) { return ("Invited", .neutral) }
        if let turn = jamiya.turns[uid] { return ("Round \(turn)", .jamiya) }
        return ("No turn yet", .neutral)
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
                               : (isHost ? "\(missing) place\(missing == 1 ? " is" : "s are") still open. Pick a new start date."
                                         : "\(missing) place\(missing == 1 ? " is" : "s are") still open. \(hostName) will pick a new date."),
                           tone: .warning)
                if isHost { newDateButton }
            }
        }
    }

    private var newDateButton: some View {
        Button("Pick a new start date") { showDateEdit = true }
            .buttonStyle(.benah(.secondary))
    }

    // MARK: - Bottom bar (only to choose a turn; changing it is in the ⋯ menu)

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
