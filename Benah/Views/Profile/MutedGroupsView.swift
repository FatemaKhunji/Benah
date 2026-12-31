// MutedGroupsView.swift
// Profile → Muted groups: the groups the person is in and muted from their ⋯ menu, with an
// Unmute button. A muted group sends no phone alerts. Muting itself still happens in the
// group's menu. A group that was deleted, or that the person left, is not listed.
//
// 📘 Learning note: one saved list
// The muted groups are only a list of group ids on the person's profile (`mutedGroupIds`).
// This screen reads that list, looks up each group's name, and unmuting just removes the id.

import SwiftUI

struct MutedGroupsView: View {
    private struct MutedGroup: Identifiable {
        let id: String
        let name: String
        let module: Module
    }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var groups: [MutedGroup] = []
    @State private var hasLoaded = false

    private var mutedIds: [String] { session.currentUser?.mutedGroupIds ?? [] }

    var body: some View {
        Group {
            if !hasLoaded {
                List {
                    ForEach(0..<3, id: \.self) { _ in SkeletonRow(iconSize: 32, iconRadius: 9) }
                }
                .scrollContentBackground(.hidden)
            } else if groups.isEmpty {
                EmptyStateView(icon: .mute, title: "No muted groups", message: "")
            } else {
                List(groups) { group in
                    HStack(spacing: Space.s12) {
                        // The group's own icon, in its own colour: Jam'iya, Qattah or Lammah.
                        BenahIconView(icon(of: group.module), size: 18)
                            .foregroundStyle(group.module.color)
                            .frame(width: 32, height: 32)
                            .background(group.module.tint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text(group.module.displayName)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                        Button("Unmute") { Task { await unmute(group) } }
                            .buttonStyle(.borderless)
                            .benahFont(.labelM)
                            .accessibilityLabel("Unmute \(group.name)")
                    }
                    .padding(.vertical, 2)
                }
                .scrollContentBackground(.hidden)
            }
        }
        // Fill the whole screen, also when there is only the empty message.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .navigationTitle("Muted groups")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Muted groups")
        .task { await load() }
    }

    private func icon(of module: Module) -> BenahIcon {
        switch module {
        case .jamiya: .jamiya
        case .qattah: .qattah
        case .lammah: .lammah
        }
    }

    /// Looks each muted id up as a Jam'iya, a Qattah, then a Lammah, all at the same time.
    /// Only groups that still exist and that I am still in are kept.
    private func load() async {
        let store = session.store
        let ids = mutedIds
        guard let me = session.userId else { return }
        var found: [MutedGroup] = []
        await withTaskGroup(of: MutedGroup?.self) { group in
            for id in ids {
                group.addTask {
                    if let jamiya = try? await store.get(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(id)") {
                        return jamiya.joinedIds.contains(me) ? MutedGroup(id: id, name: jamiya.name, module: .jamiya) : nil
                    }
                    if let qattah = try? await store.get(Qattah.self, at: "\(FirestorePath.qattahs)/\(id)") {
                        let isIn = qattah.participantIds.contains(me) && !qattah.hasLeft(me)
                        return isIn ? MutedGroup(id: id, name: qattah.title, module: .qattah) : nil
                    }
                    if let lammah = try? await store.get(Lammah.self, at: "\(FirestorePath.lammahs)/\(id)") {
                        return lammah.participantIds.contains(me) ? MutedGroup(id: id, name: lammah.title, module: .lammah) : nil
                    }
                    return nil
                }
            }
            for await item in group { if let item { found.append(item) } }
        }
        groups = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        hasLoaded = true
    }

    private func unmute(_ group: MutedGroup) async {
        guard var user = session.currentUser else { return }
        user.mutedGroupIds = (user.mutedGroupIds ?? []).filter { $0 != group.id }
        do {
            try await session.saveProfile(user)
            groups.removeAll { $0.id == group.id }
            toasts.show("\(group.name) unmuted")
        } catch {
            toasts.show("Couldn't save. Try again.", tone: .danger)
        }
    }
}
