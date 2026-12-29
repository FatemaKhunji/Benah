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
    /// It still exists, but I'm not in it any more (I left, or the host removed me).
    @State private var isOut = false
    @State private var confirmDelete = false
    @State private var busy = false
    @State private var showReport = false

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
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // An administrator is looking at this group (task X2).
        .safeAreaInset(edge: .top, spacing: 0) { GroupReviewBanner(groupId: lammahId) }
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
                        ReportProblemMenuItem(isPresented: $showReport)
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete Lammah", systemImage: "trash")
                        }
                    } label: {
                        BenahIconView(.more, size: 18)
                    }
                    .accessibilityLabel("More options")
                } else if let lammah, !lammah.invitedIds.contains(myId ?? "") {
                    Menu {
                        ReportProblemMenuItem(isPresented: $showReport)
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
        .sheet(isPresented: $showReport) {
            if let lammah {
                ReportProblemView(groupId: lammah.id, groupName: lammah.title, module: .lammah,
                                  memberIds: lammah.participantIds)
            }
        }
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

    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        InvitationDetailLayout(module: .lammah, title: lammah.title,
                               hostName: names.name(lammah.hostId),
                               description: lammah.description, rows: rows, busy: busy,
                               onDecline: { Task { await decline() } },
                               onAccept: { Task { await accept() } })
    }

    private var rows: [InvitationDetailLayout.Row] {
        let count = lammah.participantIds.count
        var rows = [InvitationDetailLayout.Row(icon: .users, text: "\(count) \(count == 1 ? "person" : "people") invited")]
        if let range = lammah.dateRangeText {
            rows.append(.init(icon: .calendar, text: lammah.stage == .dateVote ? "Dates to vote on: \(range)" : "Could happen \(range)"))
        }
        if let venue = lammah.venues.first { rows.append(.init(icon: .pin, text: venue.name)) }
        rows.append(.init(icon: .vote, text: lammah.stage == .dateVote
                          ? "You'll vote on a date."
                          : "You'll pick the days you're free, then everyone votes."))
        return rows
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
