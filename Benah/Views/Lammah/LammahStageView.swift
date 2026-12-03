// LammahStageView.swift
// Opening a Lammah shows the screen for where it is now: adding your days,
// waiting for others, the matches, a vote, choosing the place, the final check or
// the confirmed plan. When the stage changes (on this phone or another), the screen
// switches by itself.

import SwiftUI

struct LammahStageView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @State private var dialog: (title: String, message: String)?

    private var uid: String { feed.currentUserId ?? "" }
    private var isHost: Bool { lammah.isHost(uid) }

    var body: some View {
        content
            .overlay {
                if let dialog {
                    SuccessDialog(title: dialog.title, message: dialog.message) { self.dialog = nil }
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: dialog?.title)
            .onChange(of: lammah.stage) { old, new in
                showDialogIfNeeded(from: old, to: new)
            }
    }

    @ViewBuilder
    private var content: some View {
        if lammah.status(of: uid) == .invited {
            InvitedView(lammah: lammah)
        } else {
            switch lammah.stage {
            case .collectingAvailability:
                if lammah.availability[uid] == nil {
                    MemberAvailabilityView(lammah: lammah, isPushed: false)
                } else {
                    WaitingForOthersView(lammah: lammah)
                }
            case .needsDecision:
                if isHost { MatchingView(lammah: lammah) } else { WaitingForOthersView(lammah: lammah) }
            case .groupDecision:
                GroupDecisionView(lammah: lammah)
            case .dateVote:
                if lammah.dateVotes[uid] == nil {
                    VoteOnDateView(lammah: lammah, isPushed: false)
                } else {
                    VoteResultsView(lammah: lammah)
                }
            case .choosingVenue:
                VenueChoosingView(lammah: lammah)
            case .venueVote:
                VenueVoteView(lammah: lammah)
            case .finalCheck:
                FinalCheckView(lammah: lammah)
            case .confirmed, .completed:
                LammahDetailsView(lammah: lammah)
            }
        }
    }

    private func showDialogIfNeeded(from old: Lammah.Stage, to new: Lammah.Stage) {
        guard isHost else { return }
        let deciding: [Lammah.Stage] = [.needsDecision, .groupDecision, .dateVote]
        guard deciding.contains(old) else { return }
        let people = lammah.joinedIds.count
        if new == .choosingVenue {
            dialog = ("Date confirmed", "All \(people) members have been notified. Next, choose the place.")
        } else if new == .finalCheck {
            dialog = ("Date confirmed", "All \(people) members have been notified. Next, check who's coming.")
        }
    }
}

/// Opened a Lammah you haven't accepted yet.
struct InvitedView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        LammahScreen(title: lammah.title) {
            LammahHeading(title: "You're invited",
                          subtitle: "\(feed.name(lammah.hostId, markYou: false)) invited you to \(lammah.title). Accept to add your days and vote.")
            if !lammah.details.isEmpty {
                Text(lammah.details).benahFont(.bodyM).foregroundStyle(Color.benah.textPrimary).benahCard()
            }
        } bottom: {
            Button("Accept") { answer(.joined) }.buttonStyle(.benah(.primary))
            Button("Decline") { answer(.declined) }.buttonStyle(.benah(.tertiary))
        }
    }

    private func answer(_ status: Lammah.MemberStatus) {
        guard let uid = feed.currentUserId else { return }
        var copy = lammah
        copy.memberStatus[uid] = status
        Task { await feed.save(copy) }
        if status == .declined {
            toasts.show("Invitation declined")
            navigator.popToRoot()
        }
    }
}
