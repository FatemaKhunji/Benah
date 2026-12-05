// WaitingRoomView.swift
// Figma: WaitingHost_FatimaAlrafaei_202406461, Waiting-TurnConfirmedHost, ReadyToStartHostNotification,
//        OfficeCircle-WaitingParticipant, LeaveBeforeStart, LeftJamiya, FamilyCircle-WaitingYousifParticipant
// Tasks: J3 · Invite & host waiting room, J6 · Member waiting & leave
//
// Before a Jam'iya starts. The host shares the join code, invites people, answers
// join requests and starts it once every turn is taken. Members choose a turn or leave.
// Someone who was invited sees Accept / Decline first.

import SwiftUI
import UIKit

struct WaitingRoomView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var requests: [JoinRequest] = []
    @State private var showInvite = false
    @State private var confirmLeave = false
    @State private var confirmDecline = false
    @State private var busy = false
    @State private var showEdit = false
    @State private var memberToRemove: String?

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
                if isHost {
                    StepProgressHeader(step: 4, total: 4, label: "Invite")
                }
                JamiyaTitle(title: jamiya.name,
                            subtitle: "\(jamiya.monthlyContribution.formatted()) a month · \(jamiya.memberCount) monthly turns · "
                                + (isHost ? "you are the host" : "hosted by \(hostName)"),
                            badge: "Waiting to start", badgeTone: .warning)

                if isInvited {
                    invitationCard
                } else {
                    if isHost && jamiya.isReadyToStart {
                        NoticeCard(icon: .check, title: "\(jamiya.name) is ready",
                                   message: "All \(jamiya.memberCount) members have joined and every turn is taken. You can start it now.",
                                   tone: .success)
                    }
                    joinCodeCard
                    membersCard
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
            if isHost { hostBar }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isHost {
                    Menu {
                        Button { showEdit = true } label: { Label("Edit details", systemImage: "pencil") }
                        if jamiya.openPlaces > 0 {
                            Button { showInvite = true } label: { Label("Invite people", systemImage: "person.badge.plus") }
                        }
                        ShareLink(item: shareText) { Label("Share join code", systemImage: "square.and.arrow.up") }
                    } label: {
                        BenahIconView(.more, size: 18)
                    }
                    .accessibilityLabel("More options")
                } else {
                    ShareLink(item: shareText) { BenahIconView(.share, size: 18) }
                        .accessibilityLabel("Share join code")
                }
            }
        }
        .sheet(isPresented: $showInvite) {
            InvitePeopleView(jamiya: jamiya)
        }
        .fullScreenCover(isPresented: $showEdit) {
            CreateJamiyaFlow(editing: jamiya)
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
        .alert("Decline the invitation?", isPresented: $confirmDecline) {
            Button("Decline", role: .destructive) { Task { await declineInvitation() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(hostName) will be notified.")
        }
        .task(id: isHost) { await listenForRequests() }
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

            Button("Accept invitation") { Task { await acceptInvitation() } }
                .buttonStyle(.benah(.primary))
                .disabled(busy)
            Button("Decline") { confirmDecline = true }
                .buttonStyle(.benah(.tertiary))
                .disabled(busy)
        }
        .benahCard()
    }

    // MARK: - Join code

    private var joinCodeCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Join code").benahFont(.overline).foregroundStyle(Color.benah.textSecondary)
            HStack(spacing: Space.s8) {
                Text(jamiya.joinCode)
                    .benahFont(.amountL)
                    .foregroundStyle(Color.benah.textPrimary)
                    .textSelection(.enabled)
                Spacer()
                Button("Copy") {
                    UIPasteboard.general.string = jamiya.joinCode
                    toasts.show("Join code copied", tone: .info, reduceMotion: reduceMotion)
                }
                .buttonStyle(.benah(.secondary, size: .small))
                ShareLink(item: shareText) {
                    BenahIconView(.share, size: 18)
                        .foregroundStyle(Color.benah.brandNavy)
                        .frame(width: 36, height: 36)
                        .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .accessibilityLabel("Share join code")
            }
            Text(isHost ? "Anyone with this code can ask to join. You review each request."
                        : "Share with people you trust. \(hostName) approves each request.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)

            if isHost {
                ForEach(requests) { request in requestRow(request) }
            }
        }
        .benahCard()
    }

    private func requestRow(_ request: JoinRequest) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .top, spacing: Space.s8) {
                BenahIconView(.users, size: 18).foregroundStyle(Color.benah.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Join request").benahFont(.bodyMStrong).foregroundStyle(Color.benah.warning)
                    Text("\(request.requesterName) used your code.")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            HStack(spacing: Space.s8) {
                Button("Approve") { Task { await answer(request, approve: true) } }
                    .buttonStyle(.benah(.primary, size: .small))
                Button("Decline") { Task { await answer(request, approve: false) } }
                    .buttonStyle(.benah(.tertiary, size: .small))
            }
            .disabled(busy)
        }
        .padding(Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.warningTint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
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
                MemberRow(name: names.name(uid), detail: memberDetail(uid),
                          badge: memberBadge(uid).text, badgeTone: memberBadge(uid).tone)
                    .contextMenu {
                        if isHost && uid != myId {
                            Button(role: .destructive) { memberToRemove = uid } label: {
                                Label("Remove from \(jamiya.name)", systemImage: "person.badge.minus")
                            }
                        }
                    }
                    .accessibilityAction(named: "Remove") {
                        if isHost && uid != myId { memberToRemove = uid }
                    }
            }
            if isHost && jamiya.memberIds.count > 1 {
                Text("Press and hold a member to remove them.")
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

    private func memberDetail(_ uid: String) -> String {
        if uid == myId { return isHost ? "You · Host" : "You" }
        if uid == jamiya.hostId { return "Host" }
        if jamiya.invited.contains(uid) { return "Invited · not accepted yet" }
        return "Joined"
    }

    private func memberBadge(_ uid: String) -> (text: String, tone: BadgeTone) {
        if jamiya.invited.contains(uid) { return ("Invited", .neutral) }
        if let turn = jamiya.turns[uid] { return ("Turn \(turn)", .jamiya) }
        return ("No turn yet", .neutral)
    }

    // MARK: - Member: turn & leave

    private var turnCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Turns chosen: \(jamiya.chosenTurnCount) of \(jamiya.memberCount)")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.jamiya)
            if let myTurn {
                Text("Your turn: \(jamiya.roundText(myTurn)). You can change it until \(hostName) starts.")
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
            Text("You can leave any time before \(hostName) starts the Jam'iya.")
                .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            Button("Leave \(jamiya.name)") { confirmLeave = true }
                .buttonStyle(.benah(.destructive))
                .disabled(busy)
        }
        .padding(.top, Space.s8)
    }

    // MARK: - Host bottom bar

    @ViewBuilder
    private var hostBar: some View {
        BottomActionBar {
            if myTurn == nil {
                NavigationLink("Choose your turn") { ChooseTurnView(jamiyaId: jamiya.id) }
                    .buttonStyle(.benah(.primary))
            } else if jamiya.isReadyToStart {
                NavigationLink("Review and start") { StartJamiyaView(jamiya: jamiya) }
                    .buttonStyle(.benah(.primary))
            } else if jamiya.openPlaces > 0 {
                Button("Invite people") { showInvite = true }
                    .buttonStyle(.benah(.primary))
            } else {
                Button("Waiting for everyone to choose a turn") {}
                    .buttonStyle(.benah(.primary))
                    .disabled(true)
            }
        }
    }

    private var shareText: String {
        "Join my Jam'iya \"\(jamiya.name)\" on Benah. Open Jam'iya → Join with code and enter \(jamiya.joinCode)"
    }

    // MARK: - Actions

    private func listenForRequests() async {
        guard isHost, let service, let myId else { return }
        do {
            for try await notes in session.store.listen(AppNotification.self, in: FirestorePath.notifications(of: myId)) {
                requests = await service.pendingRequests(for: jamiya.id, notes: notes)
            }
        } catch {}
    }

    private func answer(_ request: JoinRequest, approve: Bool) async {
        guard let service else { return }
        busy = true
        defer { busy = false }
        do {
            if approve { try await service.approve(request) } else { try await service.decline(request) }
            requests.removeAll { $0.id == request.id }
            toasts.show(approve ? "\(request.requesterName) joined" : "Request declined",
                        tone: .success, reduceMotion: reduceMotion)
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
