// LammahDetailView.swift
// Figma: LammahHome-* cards open here; Participants-HudaInvited (the people button)
// Task: L3+ · Open one Lammah
//
// Opens one Lammah and shows the right screen for its stage, like JamiyaDetailView:
//   invited (not accepted yet)  → the invitation below
//   collectingAvailability      → LammahAvailabilityView
//   dateVote                    → LammahDateVoteView
//   venueVote                   → LammahVenueView
//   confirmed / completed       → LammahPlanView
// It listens live, so when the host moves the Lammah on, everyone's screen switches by itself.
// The top bar has the people button for every stage, and the host also gets Delete.

import SwiftUI
import UIKit

struct LammahDetailView: View {
    let lammahId: String

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var lammah: Lammah?
    @State private var isGone = false
    @State private var confirmDelete = false
    @State private var busy = false

    private var myId: String? { session.currentUser?.id }

    var body: some View {
        Group {
            if let lammah {
                stageView(lammah)
            } else if isGone {
                ContentUnavailableView("This Lammah was deleted",
                                       systemImage: "trash",
                                       description: Text("The host cancelled it, or you're no longer in it."))
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .toolbar {
            if let lammah, let day = lammah.confirmedDate {
                ToolbarItem(placement: .topBarTrailing) {
                    AddToCalendarButton(
                        draft: .lammahGathering(title: lammah.title, day: day, parts: lammah.confirmedParts))
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let lammah, !lammah.invitedIds.contains(myId ?? "") {
                    NavigationLink {
                        LammahParticipantsView(lammah: lammah)
                    } label: {
                        BenahIconView(.users, size: 18)
                    }
                    .accessibilityLabel("Participants")
                }
                if let lammah, lammah.isHost(myId) {
                    Menu {
                        // Anyone with the code joins straight away (Lammah tab → + → Join with a code).
                        if lammah.stage != .completed {
                            ShareLink(item: "Join my Lammah \"\(lammah.title)\" on Benah: open the Lammah tab, tap + then Join with a code, and enter \(lammah.joinCode)") {
                                Label("Share join code \(lammah.joinCode)", systemImage: "square.and.arrow.up")
                            }
                            Button { UIPasteboard.general.string = lammah.joinCode } label: {
                                Label("Copy join code", systemImage: "doc.on.doc")
                            }
                            Divider()
                        }
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete Lammah", systemImage: "trash")
                        }
                    } label: {
                        BenahIconView(.more, size: 18)
                    }
                    .accessibilityLabel("More options")
                }
            }
        }
        .alert("Delete \(lammah?.title ?? "this Lammah")?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await deleteLammah() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Everyone invited will be told it was cancelled. This can't be undone.")
        }
        .lammahDateConfirmedDialog()
        .lammahPopup(isPresented: .constant(mustAnswerDate), mustAnswer: true) { dateFitPopup }
        .task { await listen() }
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

    // MARK: - A date that doesn't suit me

    private var mustAnswerDate: Bool {
        guard let lammah, let myId else { return false }
        return lammah.needsDateFitAnswer(myId)
    }

    @ViewBuilder
    private var dateFitPopup: some View {
        if let lammah, let day = lammah.confirmedDate {
            LammahPopupHeader(
                title: "This date doesn't suit you",
                message: "\(lammah.title) is going ahead on \(day.lammahShortDay), a day you didn't say you're free. Do you want to stay in or leave?")
            Button {
                Task { await stay() }
            } label: {
                if busy { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Continue anyway") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(busy)
            Button("Leave the Lammah") { Task { await leave() } }
                .buttonStyle(.benah(.destructive))
                .disabled(busy)
        }
    }

    private func stay() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).stayDespiteDate(lammahId)
            toasts.show("You're still in.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func leave() async {
        guard let me = session.currentUser, let title = lammah?.title else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).declineInvitation(lammahId)
            toasts.show("You left \(title).", tone: .info, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    // MARK: - Data

    private func listen() async {
        guard let me = session.currentUser else { return }
        let service = LammahService(store: session.store, me: me)
        do {
            for try await latest in service.watch(lammahId) {
                // Removed by the host: the same as gone for me.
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

                if !lammah.description.isEmpty {
                    Text(lammah.description)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                }

                VStack(alignment: .leading, spacing: Space.s12) {
                    infoRow(.users, "\(lammah.participantIds.count) \(lammah.participantIds.count == 1 ? "person" : "people") invited")
                    if let range = lammah.dateRangeText {
                        infoRow(.calendar, lammah.stage == .dateVote ? "Dates to vote on: \(range)" : "Could happen \(range)")
                    }
                    if let venue = lammah.venues.first {
                        infoRow(.pin, venue.name)
                    }
                    infoRow(.vote, lammah.stage == .dateVote
                            ? "You'll vote on a date."
                            : "You'll pick the days you're free, then everyone votes.")
                }
                .benahCard()
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button("Accept invitation") { Task { await accept() } }
                    .buttonStyle(.benah(.primary))
                    .disabled(busy)
                Button("Decline") { Task { await decline() } }
                    .buttonStyle(.benah(.destructive))
                    .disabled(busy)
            }
        }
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
