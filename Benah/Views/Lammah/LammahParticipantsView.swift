// LammahParticipantsView.swift
// Figma: Participants-HudaInvited, Lammah-Khalid (_GhufranShehab_202406259, _SarahAljannusani_202405883)
// Task: L24 · Who's in
//
// Everyone in the Lammah: the host first, then members, then people who haven't accepted yet.
// The host removes someone by swiping left on their row.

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
                        SwipeActionsRow(actions: removeActions(for: id), style: .square) {
                            row(id)
                                .padding(.horizontal, Space.s16)
                                .padding(.vertical, Space.s12)
                        }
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

    /// The host swipes left on anyone else to remove them.
    private func removeActions(for id: String) -> [SwipeAction] {
        guard lammah.isHost(myId), id != lammah.hostId, !lammah.isOver else { return [] }
        return [SwipeAction(title: "Remove", icon: .trash, tint: Color.benah.danger) { personToRemove = id }]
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
        if id == lammah.hostId { return "Organiser" }
        if lammah.invitedIds.contains(id) { return "Invited" }
        return "Member"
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

    /// The host picks the new host themselves; otherwise it's random.
    @State private var isChoosing = false
    /// The member picked in "Choose a member".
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
                 : isHost ? "Transfer hosting to another member before you leave. The new host will be notified."
                 : "Your days and votes will be removed.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            if isHost && !others.isEmpty {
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
                if isHost {
                    Button {
                        Task { await leave() }
                    } label: {
                        if isLeaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Leave Lammah") }
                    }
                    .buttonStyle(LammahLeaveButtonStyle())
                    .disabled(isLeaving || cannotHandOver || needsMember)
                } else {
                    Button {
                        Task { await leave() }
                    } label: {
                        if isLeaving { ProgressView() } else { Text("Leave") }
                    }
                    .buttonStyle(.benah(.destructive))
                    .disabled(isLeaving)
                }
            }
        }
        .padding(Space.s20)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await names.load(lammah.participantIds, from: session.store) }
    }

    /// "Choose a member" with nobody picked yet.
    private var needsMember: Bool { isHost && isChoosing && newHost == nil }

    private func optionCard(symbol: String, title: String, detail: String, isOn: Bool,
                            action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        return Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            HStack(spacing: Space.s12) {
                Image(systemName: symbol)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.brandNavyTint,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                selectionMark(isOn)
            }
            .padding(Space.s12)
            .background(isOn ? Color.benah.brandNavyTint : Color.benah.bgSurface, in: shape)
            .overlay(shape.strokeBorder(isOn ? Color.benah.brandNavy : Color.benah.borderDefault, lineWidth: 1))
            .contentShape(shape)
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
                        selectionMark(newHost == id)
                    }
                    .padding(.vertical, Space.s12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(newHost == id ? .isSelected : [])
                if id != others.last { Divider() }
            }
        }
        .padding(.horizontal, Space.s12)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    /// A tick in a circle when picked, a plain grey dot when not.
    private func selectionMark(_ isOn: Bool) -> some View {
        Image(systemName: isOn ? "checkmark.circle" : "circle.fill")
            .font(.system(size: 20))
            .foregroundStyle(isOn ? Color.benah.brandNavy : Color.benah.borderDefault)
            .accessibilityHidden(true)
    }

    private func leave() async {
        guard let me = session.currentUser else { return }
        isLeaving = true
        defer { isLeaving = false }
        do {
            let service = LammahService(store: session.store, me: me)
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

/// Solid red for "Leave Lammah"; grey while it can't be tapped.
private struct LammahLeaveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .benahFont(.bodyMStrong)
            .foregroundStyle(isEnabled ? Color.benah.textOnBrand : Color.benah.textTertiary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isEnabled ? Color.benah.danger : Color.benah.bgSunken,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
