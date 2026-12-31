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
// The ⋯ menu has Participants, Report a problem and Leave for every stage. The host also gets
// the join code and Delete.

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
            if let lammah, let day = lammah.confirmedDate {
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
            Text("Everyone invited will be told it was cancelled. This can't be undone.")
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
            // Anyone with the code joins straight away (Lammah tab → + → Join with a code).
            if lammah.isHost(myId) && lammah.stage != .completed {
                ShareLink(item: lammah.joinShareText) {
                    Label("Share join code \(lammah.joinCode)", systemImage: "square.and.arrow.up")
                }
                Divider()
            }
            if lammah.invitedIds.contains(myId ?? "") {
                rulesItem
            } else {
                Button { openedParticipants = lammah } label: {
                    Label("Participants", systemImage: "person.2")
                }
                Divider()
                rulesItem
                ReportProblemMenuItem(isPresented: $showReport)
                if !lammah.isOver {
                    Button(role: .destructive) { leaving = lammah } label: {
                        Label("Leave Lammah", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
                if lammah.isHost(myId) {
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
            toasts.show("\(title) was deleted. Everyone invited has been told.",
                        tone: .info, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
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
                LammahIconTile(size: 56)
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("You're invited")
                        .benahFont(.overline)
                        .foregroundStyle(Color.benah.lammah)
                    Text(lammah.title)
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("From \(names.name(lammah.hostId))")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }

                VStack(alignment: .leading, spacing: Space.s12) {
                    // The host's details sit with the rest of the information.
                    if !lammah.description.isEmpty {
                        infoRow(.info, lammah.description)
                    }
                    // What has been decided so far, so someone joining late sees it.
                    if let when = lammah.confirmedWhenText {
                        infoRow(.calendar, "Date decided: \(when)")
                    } else if let range = lammah.dateRangeText {
                        infoRow(.calendar, lammah.stage == .dateVote ? "Dates to vote on: \(range)" : "Could happen \(range)")
                    }
                    if let venue = lammah.confirmedVenue {
                        infoRow(.pin, "Place: \(venue.name)")
                        // Place first: the place is the offer, so everything about it is here.
                        if lammah.approach == .placeFirst {
                            placeDetails(venue)
                        }
                    } else {
                        infoRow(.pin, "Place not decided yet")
                    }
                    if let next = nextStepText {
                        infoRow(.vote, next)
                    }
                }
                .benahCard()

                invitedList
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                if session.isLimited {
                    Text("Your account is restricted, so you can't accept invitations for now.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                }
                Button("Accept invitation") {
                    // Paused for me? Say so now, not after the rule pages.
                    if let paused = FeatureFlags.shared.pausedMessage(.lammah, .join) {
                        toasts.show(paused, tone: .danger, reduceMotion: reduceMotion)
                    } else if session.hasAcceptedTerms(for: .lammah) {
                        Task { await accept() }
                    } else {
                        showAgreement = true // the rules are accepted once per account
                    }
                }
                .buttonStyle(.benah(.primary))
                .needsConnection()
                .disabled(busy || session.isLimited)
                Button("Decline") { confirmDecline = true }
                    .buttonStyle(.benah(.destructive))
                    .disabled(busy)
            }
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

    /// What I'll be asked to do if I join. Nil once the date and place are both fixed.
    private var nextStepText: String? {
        switch lammah.stage {
        case .collectingAvailability: "You'll pick the days you're free."
        case .dateVote: lammah.timeVoteDay != nil ? "You'll vote on the time." : "You'll vote on a date."
        case .venueVote: lammah.isVenueVoteOpen ? "You'll vote on the place." : "The place is being chosen."
        case .confirmed, .completed: nil
        }
    }

    /// Everyone the host invited, whether or not they've joined yet.
    private var invitedList: some View {
        let invited = lammah.participantIds.filter { $0 != lammah.hostId }
        return VStack(alignment: .leading, spacing: Space.s12) {
            Text("Invited")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(invited, id: \.self) { id in
                HStack(spacing: Space.s12) {
                    AvatarView(initials: names.name(id).initials)
                    Text(names.display(id, me: session.currentUser?.id))
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .benahCard()
    }

    /// The area, map link, notes and costs, lined up under the place's name.
    private func placeDetails(_ venue: Venue) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            if !venue.area.isEmpty {
                Text(venue.area).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
            if let url = venue.lammahMapURL {
                Link(destination: url) {
                    Text("Open in maps")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.brandNavy)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Open \(venue.name) in maps")
            }
            if !venue.notes.isEmpty {
                Text(venue.notes)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let cost = venue.cost {
                InfoRow(label: "Price", value: cost.price.formatted())
                if let deposit = cost.deposit {
                    InfoRow(label: "Booking deposit", value: deposit.formatted())
                }
                if let insurance = cost.insurance {
                    InfoRow(label: "Insurance (returned)", value: insurance.formatted())
                }
                InfoRow(label: "Split", value: cost.split == .equal ? "Equal shares" : "Adult 1.0 · Child 0.5")
            } else {
                Text("No shared cost").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
        }
        .padding(.leading, 24 + Space.s12) // under the text of the rows above
    }

    private func infoRow(_ icon: BenahIcon, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(icon, size: 18)
                .foregroundStyle(Color.benah.lammah)
                .frame(width: 24)
            Text(text)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textPrimary)
        }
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
