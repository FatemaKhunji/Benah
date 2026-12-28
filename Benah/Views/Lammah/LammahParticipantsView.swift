// LammahParticipantsView.swift
// Figma: Participants-HudaInvited, Lammah-Khalid (_GhufranShehab_202406259, _SarahAljannusani_202405883)
// Task: L24 · Who's in
//
// Everyone in the Lammah: the host first, then members, then people who haven't accepted yet.
// Each row has a badge that fits the current step (shared days, voted, going…).

import SwiftUI

struct LammahParticipantsView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }

    /// Host, then members, then people still invited.
    private var ordered: [String] {
        let rest = lammah.participantIds.filter { $0 != lammah.hostId }
        let members = rest.filter { !lammah.invitedIds.contains($0) }
        let invited = rest.filter { lammah.invitedIds.contains($0) }
        return [lammah.hostId] + members + invited
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("Who's in")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Space.s16)

                VStack(spacing: 0) {
                    ForEach(Array(ordered.enumerated()), id: \.element) { index, id in
                        row(id)
                            .padding(.vertical, Space.s12)
                            .overlay(alignment: .bottom) { if index < ordered.count - 1 { Divider() } }
                    }
                }
                .padding(.horizontal, Space.s16)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

                if lammah.isHost(myId) {
                    Text("\(lammah.memberCount) joined · \(lammah.invitedIds.count) waiting to accept")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, Space.s32)
        }
        .benahScreenBackground()
        .navigationTitle("Participants")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .task { await names.load(lammah.participantIds, from: session.store) }
    }

    private func row(_ id: String) -> some View {
        let status = badge(for: id)
        return HStack(spacing: Space.s12) {
            AvatarView(initials: names.name(id).initials)
            VStack(alignment: .leading, spacing: 2) {
                Text(names.display(id, me: myId))
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(subtitle(for: id))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer(minLength: Space.s8)
            // Who has answered is for the host only.
            if lammah.isHost(myId) { StatusBadge(status.text, tone: status.tone) }
        }
        .accessibilityElement(children: .combine)
    }

    private func subtitle(for id: String) -> String {
        if id == lammah.hostId { return "Organiser" }
        if lammah.invitedIds.contains(id) { return "Invited" }
        return "Member"
    }

    private func badge(for id: String) -> (text: String, tone: BadgeTone) {
        if lammah.invitedIds.contains(id) { return ("Invited", .info) }
        if lammah.unavailable.contains(id) { return ("Can't make it", .warning) }
        switch lammah.stage {
        case .collectingAvailability:
            return lammah.hasSharedAvailability(id) ? ("Shared days", .success) : ("Waiting", .neutral)
        case .dateVote:
            return lammah.dateVotes[id] != nil && !lammah.needsRevote(id) ? ("Voted", .success) : ("Waiting", .neutral)
        case .venueVote:
            if lammah.isVenueVoteOpen {
                return lammah.venueVotes[id] != nil && !lammah.needsRevote(id) ? ("Voted", .success) : ("Waiting", .neutral)
            }
            return id == lammah.hostId ? ("Host", .brand) : ("Joined", .success)
        case .confirmed, .completed:
            switch lammah.attendance?[id] {
            case .some(true): return ("Going", .success)
            case .some(false): return ("Not going", .danger)
            case .none: return id == lammah.hostId ? ("Host", .brand) : ("Not answered", .neutral)
            }
        }
    }
}
