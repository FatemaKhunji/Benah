// LammahDetailView.swift
// Figma: LammahHome-* cards open here; Participants-HudaInvited (⋯ → Participants)
// Task: L3+ · Open one Lammah
//
// Opens one Lammah and shows the right screen for its stage, like JamiyaDetailView:
//   invited (not accepted yet)  → the invitation below
//   collectingAvailability      → LammahAvailabilityView
//   dateVote                    → LammahDateVoteView
//   venueVote                   → LammahVenueView
//   confirmed / completed       → LammahPlanView
// It listens live, so when the host moves the Lammah on, everyone's screen switches by itself.
// The ⋯ menu has Participants, Mute, Report a problem and Leave for every stage. The host also gets
// Remind everyone waiting and Delete. The join code is on the page itself (LammahJoinCode).

import SwiftUI

struct LammahDetailView: View {
    let lammahId: String

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var lammah: Lammah?
    @State private var isGone = false
    /// It still exists, but I'm not in it any more (I left, or the host removed me).
    @State private var isOut = false
    @State private var confirmDelete = false
    @State private var busy = false
    @State private var showReport = false
    @State private var showRules = false
    /// The Lammah as it was when Participants or Leave was tapped. Kept apart from the live copy,
    /// which goes away the moment I leave, while those screens are still open.
    @State private var openedParticipants: Lammah?
    @State private var leaving: Lammah?
    @State private var hasLeft = false

    private var myId: String? { session.currentUser?.id }

    var body: some View {
        Group {
            if let lammah {
                stageView(lammah)
            } else if isGone {
                ContentUnavailableView(isOut ? "You're not in this Lammah" : "This Lammah was deleted",
                                       systemImage: isOut ? "person.slash" : "trash",
                                       description: Text(isOut ? "You left, or the host removed you."
                                                              : "The host cancelled it."))
            } else {
                LammahDetailSkeleton()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // An administrator is looking at this group (task X2).
        .safeAreaInset(edge: .top, spacing: 0) { GroupReviewBanner(groupId: lammahId) }
        .benahScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let lammah, !lammah.isCancelled, let day = lammah.confirmedDate {
                ToolbarItem(placement: .topBarTrailing) {
                    AddToCalendarButton(
                        draft: .lammahGathering(title: lammah.title, day: day, parts: lammah.confirmedParts))
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            if let lammah {
                ToolbarItem(placement: .topBarTrailing) { optionsMenu(lammah) }
            }
        }
        .navigationDestination(item: $openedParticipants) { LammahParticipantsView(lammah: $0) }
        // The page closes once the pop-up is gone, so the two don't close at the same time.
        .sheet(item: $leaving, onDismiss: { if hasLeft { dismiss() } }) { lammah in
            LammahLeaveSheet(lammah: lammah) { hasLeft = true }
        }
        .alert("Delete \(lammah?.title ?? "this Lammah")?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await deleteLammah() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Everyone who joined will be told it was cancelled. This can't be undone.")
        }
        .lammahDateConfirmedDialog(lammahId)
        // "This date doesn't suit you": only inside the Lammah it is about.
        .lammahDateFitPrompt(lammah)
        .sheet(isPresented: $showReport) {
            if let lammah {
                ReportProblemView(groupId: lammah.id, groupName: lammah.title, module: .lammah,
                                  memberIds: lammah.participantIds)
            }
        }
        .sheet(isPresented: $showRules) { GroupRulesSheet(module: .lammah) }
        .task { await listen() }
    }

    private var rulesItem: some View {
        Button { showRules = true } label: { Label("Lammah rules", systemImage: "list.bullet.clipboard") }
    }

    /// The ⋯ menu. Someone only invited just sees the rules.
    private func optionsMenu(_ lammah: Lammah) -> some View {
        Menu {
            if lammah.invitedIds.contains(myId ?? "") {
                rulesItem
            } else {
                Button { openedParticipants = lammah } label: {
                    Label("Participants", systemImage: "person.2")
                }
                // Dimmed when nobody is left to remind now, like in a Jam'iya.
                if lammah.isHost(myId), lammah.reminderTopic != nil {
                    let ready = LammahReminders.ready(in: lammah, by: myId)
                    Button {
                        Task {
                            await LammahReminders.send(to: ready, in: lammah, session: session,
                                                       toasts: toasts, reduceMotion: reduceMotion)
                        }
                    } label: { Label("Remind everyone waiting", systemImage: "bell.badge") }
                        .disabled(ready.isEmpty || !Connectivity.shared.isOnline)
                }
                Divider()
                rulesItem
                MuteMenuItem(groupId: lammah.id, groupName: lammah.title, session: session, toasts: toasts)
                ReportProblemMenuItem(isPresented: $showReport)
                if !lammah.isOver {
                    Button(role: .destructive) { leaving = lammah } label: {
                        Label("Leave Lammah", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
                if lammah.isHost(myId) && lammah.closedByAdminAt == nil {
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Delete Lammah", systemImage: "trash")
                    }
                }
            }
        } label: {
            BenahIconView(.more, size: 18)
        }
        .accessibilityLabel("More options")
    }

    @ViewBuilder
    private func stageView(_ lammah: Lammah) -> some View {
        if let myId, lammah.invitedIds.contains(myId) {
            LammahInvitationView(lammah: lammah)
        } else {
            switch lammah.stage {
            case .collectingAvailability: LammahAvailabilityView(lammah: lammah)
            case .dateVote: LammahDateVoteView(lammah: lammah)
            case .venueVote: LammahVenueView(lammah: lammah)
            case .confirmed, .completed: LammahPlanView(lammah: lammah)
            }
        }
    }

    // MARK: - Data

    private func listen() async {
        guard let me = session.currentUser else { return }
        let service = LammahService(store: session.store, me: me)
        do {
            for try await latest in service.watch(lammahId) {
                // Left or removed by the host: the same as gone for me.
                isOut = latest.map { !$0.participantIds.contains(me.id) } ?? false
                lammah = latest.flatMap { $0.participantIds.contains(me.id) ? $0 : nil }
                isGone = lammah == nil
                if let latest {
                    LammahAutoClose.check([latest], me: me.id, store: session.store)
                    await MemberNames.shared.load(latest.participantIds, from: session.store)
                }
            }
        } catch {
            isGone = lammah == nil
        }
    }

    private func deleteLammah() async {
        guard let me = session.currentUser, let title = lammah?.title else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).delete(lammahId)
            toasts.show("\(title) was deleted. Everyone who joined has been told.",
                        tone: .info, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - Join code

/// The host's join code on the page, the same card as in Jam'iya and Qattah. Nobody new can join
/// once it is over or closed, so it goes away then.
struct LammahJoinCode: View {
    let lammah: Lammah
    @Environment(AppSession.self) private var session

    var body: some View {
        if lammah.isHost(session.currentUser?.id), lammah.stage != .completed, !lammah.isOver {
            JoinCodeRow(code: lammah.joinCode, color: Color.benah.lammah, shareText: lammah.joinShareText)
        }
    }
}

// MARK: - Invitation

/// What an invited person sees before they join: who invited them and what it is about.
private struct LammahInvitationView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy = false
    @State private var confirmDecline = false
    @State private var showAgreement = false
    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                LammahInvitationInfo(lammah: lammah, overline: "You're invited")
                invitedList
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            InvitationAnswerBar(note: lammah.stage == .completed ? LammahError.closed.localizedDescription : nil,
                                busy: busy, canAccept: lammah.stage != .completed,
                                onDecline: { confirmDecline = true },
                                onAccept: {
                                    // Paused for me? Say so now, not after the rule pages.
                                    if let paused = FeatureFlags.shared.pausedMessage(.lammah, .join) {
                                        toasts.show(paused, tone: .danger, reduceMotion: reduceMotion)
                                    } else if !session.needsTerms(for: .lammah) {
                                        Task { await accept() }
                                    } else {
                                        showAgreement = true // the rules, only the first time
                                    }
                                })
        }
        .sheet(isPresented: $showAgreement) {
            GroupTermsSheet(module: .lammah, purpose: .join) { Task { await accept() } }
        }
        .alert("Decline the invitation?", isPresented: $confirmDecline) {
            Button("Decline", role: .destructive) { Task { await decline() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(names.name(lammah.hostId)) will be notified.")
        }
    }

    /// Everyone the host invited, whether or not they've joined yet.
    private var invitedList: some View {
        LammahNamesCard(title: "Invited", ids: lammah.participantIds.filter { $0 != lammah.hostId })
    }

    private func accept() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).acceptInvitation(lammah.id)
            toasts.show("You've joined \(lammah.title).", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func decline() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).declineInvitation(lammah.id)
            toasts.show("Invitation declined", tone: .info, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

/// Grey placeholders while a Lammah loads: the title, a summary card, then the main card.
private struct LammahDetailSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            VStack(alignment: .leading, spacing: Space.s8) {
                SkeletonBlock(width: 110, height: 12)
                SkeletonBlock(width: 220, height: 28)
            }
            VStack(spacing: Space.s16) {
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: Space.s12) {
                        SkeletonBlock(width: 40, height: 40, cornerRadius: Radius.sm)
                        SkeletonBlock(width: 170, height: 16)
                        Spacer(minLength: 0)
                    }
                }
            }
            .benahCard()
            SkeletonBlock(width: 160, height: 18)
            SkeletonBlock(height: 220, cornerRadius: Radius.lg)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s16)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}
