// LammahParticipantsView.swift
// Figma: Participants-HudaInvited, Lammah-Khalid (_GhufranShehab_202406259, _SarahAljannusani_202405883)
// Task: L24 · Who's in
//
// Everyone in the Lammah: the host first, then members, then people who haven't accepted yet.
// Each row has a badge that fits the current step (shared days, voted, going…).

import SwiftUI

struct LammahParticipantsView: View {
    /// As it was when the page opened; `live` takes over as soon as it loads.
    private let opened: Lammah

    init(lammah: Lammah) { opened = lammah }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var live: Lammah?
    @State private var personToRemove: String?
    @State private var showLeave = false

    private var lammah: Lammah { live ?? opened }
    private var iAmIn: Bool { myId.map(lammah.participantIds.contains) ?? false }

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

                if iAmIn && !lammah.isOver {
                    Button("Leave the Lammah") { showLeave = true }
                        .buttonStyle(.benah(.destructive))
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, Space.s32)
        }
        .benahScreenBackground()
        .navigationTitle("Participants")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .task(id: lammah.participantIds) { await names.load(lammah.participantIds, from: session.store) }
        .task { await listen() }
        .sheet(isPresented: $showLeave) {
            LammahLeaveSheet(lammah: lammah) { dismiss() }
        }
        .alert("Remove \(personToRemove.map { names.firstName($0) } ?? "member")?",
               isPresented: Binding(get: { personToRemove != nil }, set: { if !$0 { personToRemove = nil } }),
               presenting: personToRemove) { id in
            Button("Remove", role: .destructive) { Task { await remove(id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("They leave this Lammah and their answers are deleted.")
        }
    }

    private func listen() async {
        guard let me = session.currentUser else { return }
        do {
            for try await latest in LammahService(store: session.store, me: me).watch(opened.id) {
                if let latest { live = latest }
            }
        } catch {}
    }

    private func remove(_ userId: String) async {
        guard let me = session.currentUser else { return }
        do {
            try await LammahService(store: session.store, me: me).removeMember(userId, from: lammah.id)
            toasts.show("\(names.firstName(userId)) was removed.", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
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
            if lammah.isHost(myId) && id != lammah.hostId && !lammah.isOver {
                Button { personToRemove = id } label: {
                    BenahIconView(.trash, size: 18)
                        .foregroundStyle(Color.benah.danger)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(names.firstName(id))")
            }
        }
        .accessibilityElement(children: .contain)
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

// MARK: - Leaving

/// "Leave this Lammah?". The host also chooses who takes over, or leaves it to chance.
struct LammahLeaveSheet: View {
    let lammah: Lammah
    var onLeft: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// nil = pick at random.
    @State private var newHost: String?
    @State private var isLeaving = false

    private var names: MemberNames { MemberNames.shared }
    private var isHost: Bool { lammah.isHost(session.currentUser?.id) }
    private var others: [String] { lammah.memberIds.filter { $0 != session.currentUser?.id } }
    private var cannotHandOver: Bool { isHost && others.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Leave this Lammah?")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(cannotHandOver ? "Nobody else has joined yet, so there's no one to host. Delete the Lammah instead."
                 : isHost ? "Choose who becomes the host. They'll get a notification."
                 : "Your days and votes will be removed.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            if isHost && !others.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        choice(nil, "Pick someone at random")
                        ForEach(others, id: \.self) { id in choice(id, names.name(id)) }
                    }
                }
            } else {
                Spacer(minLength: 0)
            }
            HStack(spacing: Space.s12) {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.benah(.secondary))
                    .disabled(isLeaving)
                Button {
                    Task { await leave() }
                } label: {
                    if isLeaving { ProgressView() } else { Text("Leave") }
                }
                .buttonStyle(.benah(.destructive))
                .disabled(isLeaving || cannotHandOver)
            }
        }
        .padding(Space.s20)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await names.load(lammah.participantIds, from: session.store) }
    }

    private func choice(_ id: String?, _ title: String) -> some View {
        Button { newHost = id } label: {
            HStack(spacing: Space.s12) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer(minLength: Space.s8)
                RadioView(isSelected: newHost == id)
            }
            .padding(.vertical, Space.s12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(newHost == id ? .isSelected : [])
    }

    private func leave() async {
        guard let me = session.currentUser else { return }
        isLeaving = true
        defer { isLeaving = false }
        do {
            let service = LammahService(store: session.store, me: me)
            if isHost {
                try await service.leaveAsHost(lammah.id, newHostId: newHost)
            } else {
                try await service.declineInvitation(lammah.id)
            }
            toasts.show("You left \(lammah.title).", tone: .info, reduceMotion: reduceMotion)
            dismiss()
            onLeft()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
