// YourGroupsView.swift
// Task H5 · Your groups (Sarah Aljannusani).
// Profile → Your groups: every saved group, A–Z. Tap one to see its people.
//
//   ┌ Your groups                               [+]
//   │ (FA) Family          5 people · Ali, Huda and 3 more   ›
//   │ (UF) Uni friends     3 people · Sara, Noor and Maryam  ›
//   └ "Pick a group when you start a Jam'iya and everyone in it is invited."
//
// The phone's contacts are still where people come from (team decision, Dec 2026):
// a group just remembers who you usually invite together.

import SwiftUI

struct YourGroupsView: View {
    @Environment(AppSession.self) private var session
    @State private var model: YourGroupsViewModel?
    @State private var showNewGroup = false
    @State private var openGroupId: String?
    /// The one list that is slid open.
    @State private var openRow: String?
    @State private var reloadToken = 0
    @State private var live: [LammahLiveGroup] = []
    @State private var openLiveGroup: LammahLiveGroup?

    var body: some View {
        ZStack {
            // One background for the whole page, title area included.
            Color.benah.bgCanvas.ignoresSafeArea()
            content
        }
            .benahScreenBackground() // the clean edge under the title bar
            .navigationTitle("Your lists")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNewGroup = true } label: { BenahIconView(.plus, size: 18) }
                        .accessibilityLabel("New list")
                }
            }
            .sheet(isPresented: $showNewGroup) {
                GroupEditorView { id in openGroupId = id }
            }
            .navigationDestination(item: $openGroupId) { id in GroupDetailView(groupId: id) }
            .navigationDestination(item: $openLiveGroup) { group in LiveGroupView(group: group) }
            .task(id: session.userId) {
                guard let uid = session.userId else { return }
                live = await LammahLiveGroup.load(for: uid, from: session.store)
            }
            .trackScreen("Your lists")
            .task(id: "\(session.userId ?? "")#\(reloadToken)") {
                let new = YourGroupsViewModel(session: session)
                model = new
                await new.start()
            }
    }

    @ViewBuilder
    private var content: some View {
        if let model, let error = model.errorMessage {
            ErrorStateView(message: error) { reloadToken += 1 }
        } else if let model, !model.isLoading {
            if model.groups.isEmpty && live.isEmpty {
                // Near the top (under the title), not floating in the middle, and in a
                // scroll view so the page behind the title is the same colour.
                ScrollView {
                    EmptyStateView(icon: .users, title: "No lists yet",
                                   message: "Save the people you often invite together, like Family or Uni friends.",
                                   primary: ("New list", { showNewGroup = true }))
                        .padding(.top, Space.s8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list(model)
            }
        } else {
            // Grey rows while the lists load, like Notifications (29 Dec, Sarah).
            SkeletonList(rows: 4)
                .padding(Space.s20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func list(_ model: YourGroupsViewModel) -> some View {
        let liveGroups = LammahLiveGroup.unsaved(live, saved: model.groups)
        return List {
            if !model.groups.isEmpty {
                Section {
                    ForEach(model.groups) { group in
                        SwipeButtonsRow(id: group.id, actions: [
                            SwipeButton(.delete, spoken: "Delete \(group.name)") { Task { try? await model.delete(group.id) } },
                        ], openId: $openRow) {
                            Button { openGroupId = group.id } label: { GroupRow(group: group) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            // They don't stay for long, so they come after my own lists.
            if !liveGroups.isEmpty {
                Section("Live groups") {
                    ForEach(liveGroups) { group in
                        Button { openLiveGroup = group } label: {
                            GroupRow(group: SavedGroup(id: group.id, name: group.name, personIds: group.personIds))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Section {
            } footer: {
                Text("Pick a list when you start a Jam'iya, a Lammah or a Qattah and everyone on it is ticked for you.")
            }
        }
        .listStyle(.insetGrouped)
        .closesOpenRow($openRow)
        .closesOpenRowOnScroll($openRow)
        .scrollContentBackground(.hidden)
    }
}

/// One group: initials, name, how many people and their first names.
struct GroupRow: View {
    let group: SavedGroup

    var body: some View {
        HStack(spacing: Space.s12) {
            AvatarView(initials: group.name.initials.uppercased())
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text("\(group.countText) · \(group.membersText)")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.s8)
            BenahIconView(.chevron, size: 12)
                .foregroundStyle(Color.benah.textTertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the list")
    }
}
