// LammahParticipantsView.swift
// Figma: Participants-HudaInvited, Lammah-Khalid (_GhufranShehab_202406259, _SarahAljannusani_202405883)
// Task: L24 · Who's in
//
// Everyone in the Lammah: the host first, then members, then people who haven't accepted yet.
// The host adds people at the top and reminds or removes someone by swiping left on their row.
// Leaving is in the ⋯ menu of the Lammah (LammahDetailView).

import SwiftUI

struct LammahParticipantsView: View {
    /// As it was when the page opened; `live` takes over as soon as it loads.
    private let opened: Lammah

    init(lammah: Lammah) { opened = lammah }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var live: Lammah?
    @State private var personToRemove: String?
    /// The one row that is slid open.
    @State private var openRow: String?
    @State private var showInvite = false

    private var lammah: Lammah { live ?? opened }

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
                HStack(spacing: Space.s12) {
                    Text("Who's in")
                        .benahFont(.title2)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    addButton
                }
                .padding(.top, Space.s16)

                VStack(spacing: 0) {
                    ForEach(Array(ordered.enumerated()), id: \.element) { index, id in
                        LammahMemberActionsRow(lammah: lammah, userId: id, openId: $openRow, more: removeActions(for: id)) { row(id) }
                            .padding(.horizontal, Space.s16)
                            .padding(.vertical, Space.s12)
                            .overlay(alignment: .bottom) { if index < ordered.count - 1 { Divider() } }
                    }
                }
                .background(Color.benah.bgSurface)
                .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

                if lammah.isHost(myId) {
                    Text("\(lammah.memberCount) joined · \(lammah.invitedIds.count) waiting to accept")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, Space.s32)
            .closesOpenRow($openRow)
        }
        .closesOpenRowOnScroll($openRow)
        .benahScreenBackground()
        .navigationTitle("Participants")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: lammah.participantIds) { await names.load(lammah.participantIds, from: session.store) }
        .task { await listen() }
        .sheet(isPresented: $showInvite) { LammahInviteSheet(lammah: lammah) }
        .alert("Remove \(personToRemove.map { names.firstName($0) } ?? "member")?",
               isPresented: Binding(get: { personToRemove != nil }, set: { if !$0 { personToRemove = nil } }),
               presenting: personToRemove) { id in
            Button("Remove", role: .destructive) { Task { await remove(id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(lammah.closesWhenSomeoneLeaves
                 ? "Nobody else is in this Lammah, so it will close."
                 : "They leave this Lammah and their answers are deleted.")
        }
    }

    /// Host only. Invitations go out while days are still being collected (see
    /// LammahService.invite); after that new people can only join with the code, so it shares that.
    @ViewBuilder
    private var addButton: some View {
        if lammah.isHost(myId), !lammah.isOver, lammah.stage != .completed,
           lammah.participantIds.count <= LammahRules.maxInvites {
            if lammah.stage == .collectingAvailability {
                Button { showInvite = true } label: { addLabel("Add") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add members")
            } else {
                ShareLink(item: lammah.joinShareText) { addLabel("Add with code") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add members with the join code")
            }
        }
    }

    private func addLabel(_ title: String) -> some View {
        HStack(spacing: Space.s4) {
            BenahIconView(.plus, size: 14)
            Text(title).benahFont(.labelM)
        }
        .foregroundStyle(Color.benah.brandNavy)
        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
        .contentShape(Rectangle())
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

    /// The host swipes left on anyone else to remove them.
    private func removeActions(for id: String) -> [SwipeButton] {
        guard lammah.isHost(myId), id != lammah.hostId, !lammah.isOver else { return [] }
        return [SwipeButton(.remove, spoken: "Remove \(names.name(id))") { personToRemove = id }]
    }

    private func row(_ id: String) -> some View {
        HStack(spacing: Space.s12) {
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
        }
        .accessibilityElement(children: .combine)
    }

    private func subtitle(for id: String) -> String {
        if id == lammah.hostId { return "Host" }
        if lammah.invitedIds.contains(id) { return "Invited" }
        return "Member"
    }
}

// MARK: - Leaving

/// "Leave this Lammah?". The host also chooses who takes over, or leaves it to chance.
/// With nobody to take over, the host can delete it here instead.
struct LammahLeaveSheet: View {
    let lammah: Lammah
    var onLeft: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The host picks the new host themselves; otherwise it's random.
    @State private var isChoosing = false
    /// The member picked in "Choose a member".
    @State private var newHost: String?
    @State private var isLeaving = false
    /// Read again before deleting, in case someone joined while this was open.
    @State private var refreshed: Lammah?

    private var names: MemberNames { MemberNames.shared }
    private var isHost: Bool { lammah.isHost(session.currentUser?.id) }
    private var others: [String] { (refreshed ?? lammah).memberIds.filter { $0 != session.currentUser?.id } }
    private var cannotHandOver: Bool { isHost && others.isEmpty }
    /// Only one person would be left, so it closes and there's no new host to choose.
    private var willClose: Bool { (refreshed ?? lammah).closesWhenSomeoneLeaves && !others.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Leave this Lammah?")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(cannotHandOver ? "Nobody else has joined yet, so there's no one to host. You can delete the Lammah instead. This can't be undone."
                 : willClose ? "Only one person will be left, so this Lammah will close. They'll be told."
                 : isHost ? "Transfer hosting to another member before you leave. The new host will be notified."
                 : "Your days and votes will be removed.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            if isHost && !others.isEmpty && !willClose {
                ScrollView {
                    VStack(spacing: Space.s8) {
                        optionCard(symbol: "shuffle", title: "Assign randomly",
                                   detail: "Let Benah select the new host.", isOn: !isChoosing) {
                            isChoosing = false
                            newHost = nil
                        }
                        optionCard(symbol: "person.crop.circle.badge.checkmark", title: "Choose a member",
                                   detail: "Select the new host yourself.", isOn: isChoosing) {
                            isChoosing = true
                        }
                        if isChoosing { memberList }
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
                    if isLeaving { ProgressView() }
                    else { Text(cannotHandOver ? "Delete Lammah" : isHost ? "Leave Lammah" : "Leave") }
                }
                .buttonStyle(.benah(.destructive))
                .disabled(isLeaving || needsMember)
            }
        }
        .padding(Space.s20)
        .benahScreenBackground()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await names.load(lammah.participantIds, from: session.store) }
        // Messages show over the pop-up, not hidden behind it.
        .toastHost()
    }

    /// "Choose a member" with nobody picked yet.
    private var needsMember: Bool { isHost && isChoosing && newHost == nil }

    private func optionCard(symbol: String, title: String, detail: String, isOn: Bool,
                            action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            HStack(spacing: Space.s12) {
                Image(systemName: symbol)
                    .foregroundStyle(Color.benah.lammah)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.lammahTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(detail)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                RadioView(isSelected: isOn)
            }
            .benahCard(padding: Space.s12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var memberList: some View {
        VStack(spacing: 0) {
            ForEach(others, id: \.self) { id in
                Button { newHost = id } label: {
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: names.name(id).initials)
                        Text(names.name(id))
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
                if id != others.last { Divider() }
            }
        }
        .benahCard(padding: Space.s12)
    }

    private func leave() async {
        guard let me = session.currentUser else { return }
        isLeaving = true
        defer { isLeaving = false }
        do {
            let service = LammahService(store: session.store, me: me)
            if cannotHandOver {
                // Someone joined meanwhile: don't delete it on them, offer the hand-over instead.
                if let latest = await service.fetch(lammah.id), latest.memberIds.contains(where: { $0 != me.id }) {
                    await names.load(latest.participantIds, from: session.store)
                    refreshed = latest
                    toasts.show("Someone just joined. Choose who hosts before you leave.",
                                tone: .info, reduceMotion: reduceMotion)
                    return
                }
                // Nobody to hand it to, so the button deletes it.
                try await service.delete(lammah.id)
                toasts.show("\(lammah.title) was deleted.", tone: .info, reduceMotion: reduceMotion)
                dismiss()
                onLeft()
                return
            }
            if isHost {
                try await service.leaveAsHost(lammah.id, newHostId: isChoosing ? newHost : nil)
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
