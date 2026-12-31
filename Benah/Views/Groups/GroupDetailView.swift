// GroupDetailView.swift
// Task H5 · Your groups (Sarah Aljannusani).
// One saved group: who's in it, Edit (top right) and Delete.
//
//   ┌ (FA)  Family
//   │       5 people
//   ├ People
//   │ (AH) Ali Hasan                    (swipe: Remove)
//   │ (HM) Huda Mohamed
//   └ [ Delete group ]

import SwiftUI

struct GroupDetailView: View {
    let groupId: String

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var model: YourGroupsViewModel?
    @State private var showEdit = false
    @State private var confirmDelete = false
    /// The one person's row that is slid open.
    @State private var openRow: String?
    /// Set once the group is deleted here, so the screen closes instead of saying "not found".
    @State private var deleted = false

    private var group: SavedGroup? { model?.group(groupId) }
    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        content
            .benahScreenBackground()
            .navigationTitle(group?.name ?? "List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if group != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Edit") { showEdit = true }
                    }
                }
            }
            .sheet(isPresented: $showEdit) {
                if let group { GroupEditorView(editing: group) }
            }
            .alert("Delete \(group?.name ?? "this list")?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) { Task { await delete() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The people in it won't be told, and your Jam'iyas stay the same.")
            }
            .trackScreen("List")
            .task(id: session.userId) {
                let new = YourGroupsViewModel(session: session)
                model = new
                await new.start()
            }
    }

    @ViewBuilder
    private var content: some View {
        if let model, let group = model.group(groupId) {
            details(group, model: model)
        } else if let model, !model.isLoading, !deleted {
            EmptyStateView(icon: .users, title: "List not found",
                           message: "It may have been deleted on another device.")
        } else {
            loadingList
        }
    }

    /// Grey shapes in the same places as `details`.
    private var loadingList: some View {
        List {
            Section {
                VStack(spacing: Space.s8) {
                    SkeletonBlock(width: 56, height: 56, cornerRadius: 28)
                    SkeletonBlock(width: 140, height: 20)
                    SkeletonBlock(width: 70, height: 14)
                }
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true) // the rows below say "Loading"
            }
            Section("People") {
                ForEach(0..<4, id: \.self) { _ in SkeletonRow() }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
    }

    private func details(_ group: SavedGroup, model: YourGroupsViewModel) -> some View {
        List {
            Section {
                VStack(spacing: Space.s8) {
                    AvatarView(initials: group.name.initials.uppercased(), size: .large)
                    Text(group.name)
                        .benahFont(.title2)
                        .foregroundStyle(Color.benah.textPrimary)
                        .multilineTextAlignment(.center)
                    Text(group.countText)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }

            Section {
                if group.personIds.isEmpty {
                    Text("No one in this list yet. Tap Edit to add people.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                ForEach(group.personIds, id: \.self) { id in
                    SwipeButtonsRow(id: id, actions: [
                        SwipeButton(.remove, spoken: "Remove \(names.name(id))") { Task { try? await model.remove(id, from: group.id) } },
                    ], openId: $openRow) {
                        HStack(spacing: Space.s12) {
                            AvatarView(initials: names.name(id).initials)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(names.name(id))
                                    .benahFont(.bodyMStrong)
                                    .foregroundStyle(Color.benah.textPrimary)
                                if let phone = names.phone(id) {
                                    Text(phone)
                                        .benahFont(.caption)
                                        .foregroundStyle(Color.benah.textSecondary)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } header: {
                Text("People")
            } footer: {
                Text("Swipe left on someone to take them off the list.")
            }

            // Edit is the button at the top right, so only Delete is down here.
            Section {
                Button { confirmDelete = true } label: {
                    ProfileRow(icon: .trash, title: "Delete list", isDestructive: true)
                }
            }
        }
        .listStyle(.insetGrouped)
        .closesOpenRow($openRow)
        .closesOpenRowOnScroll($openRow)
        .scrollContentBackground(.hidden)
    }

    private func delete() async {
        guard let model, let name = group?.name else { return }
        do {
            deleted = true
            try await model.delete(groupId)
            toasts.show("\(name) deleted", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            deleted = false
            toasts.show("Couldn't delete the list. Try again.", tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
