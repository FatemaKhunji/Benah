// GroupEditorView.swift
// Task H5 · Your groups (Sarah Aljannusani).
// The sheet for a new group (Home → Your Groups → Add, or Your groups → New group)
// and for editing one (group screen → Edit).
//
//   ┌ Close                       New group / Edit group
//   │ Group name  [ Family            ]
//   │ People      picked faces · search · contacts on Benah (shared PeoplePicker)
//   └ [ Create group / Save changes ]
//
// Only people who are on Benah can be added: a group is for inviting them in the app.

import SwiftUI

struct GroupEditorView: View {
    /// nil = a new group.
    var editing: SavedGroup? = nil
    /// Called with the group's id after it's saved (Home opens the new group).
    var onSaved: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var model: YourGroupsViewModel?
    @State private var name = ""
    @State private var selected: Set<String> = []
    @State private var isSaving = false
    @State private var errorMessage: String?
    /// Set once Create / Save worked. The list is then already saved, so it would match
    /// itself ("You already have a list called Uni") for the moment the sheet is closing.
    @State private var didSave = false
    /// No messages while saving or once saved: only while the person is still editing.
    private var showsChecks: Bool { !isSaving && !didSave }

    private var isNew: Bool { editing == nil }
    private var nameError: String? { model?.nameError(name, editing: editing?.id) }
    /// Shown as soon as there's a name to check (too long, or the same as another group).
    /// An empty name shows nothing: the button simply stays off until there is one.
    private var visibleNameError: String? {
        guard showsChecks, !YourGroupsViewModel.cleanName(name).isEmpty else { return nil }
        return nameError
    }
    /// Same people as another list ("Your list Family already has exactly these people.").
    private var membersError: String? { model?.membersError(selected, editing: editing?.id) }
    /// A new list when there are already 20.
    private var isFull: Bool { isNew && (model?.isFull ?? false) }
    /// Create / Save turns on only with a good name, at least one person, people that
    /// aren't exactly another list's, and room for one more list.
    private var canSave: Bool {
        model != nil && nameError == nil && membersError == nil && !isFull
            && !selected.isEmpty && hasChanges && !isSaving
    }
    private var hasChanges: Bool {
        guard let editing else { return !YourGroupsViewModel.cleanName(name).isEmpty || !selected.isEmpty }
        return YourGroupsViewModel.cleanName(name) != editing.name || selected != Set(editing.personIds)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s20) {
                    if showsChecks && isFull {
                        Label("You can have up to \(YourGroupsViewModel.maxLists) lists. Delete one to make a new one.",
                              systemImage: "exclamationmark.triangle")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.danger)
                    }
                    BenahTextField(label: "List name", text: $name, placeholder: "e.g. Family, Uni friends",
                                   helper: "Only you can see your lists.", isRequired: true,
                                   error: visibleNameError)

                    VStack(alignment: .leading, spacing: Space.s8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("People")
                                .benahFont(.title3)
                                .foregroundStyle(Color.benah.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            Text("\(selected.count) picked")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        if selected.isEmpty {
                            Text("Pick at least one person who's on Benah.")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        } else if showsChecks, let membersError {
                            Label(membersError, systemImage: "exclamationmark.triangle")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.danger)
                        }
                        if selected.count >= YourGroupsViewModel.maxMembers {
                            // The picker stops at 30, so say why the next tap does nothing.
                            Label("That's the most: \(YourGroupsViewModel.maxMembers) people on a list. Remove someone to add another.",
                                  systemImage: "person.crop.circle.badge.exclamationmark")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        PeoplePicker(selected: $selected, placesLeft: YourGroupsViewModel.maxMembers,
                                     showsSavedGroups: false, tickColor: Color.benah.brandNavy,
                                     hasJoinCode: false)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.danger)
                    }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .navigationTitle(isNew ? "New list" : "Edit list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView().tint(Color.benah.textOnBrand)
                        } else {
                            Text(isNew ? "Create list" : "Save changes")
                        }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(!canSave)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .task {
            if model == nil {
                let new = YourGroupsViewModel(session: session)
                model = new
                if let editing {
                    name = editing.name
                    selected = Set(editing.personIds)
                }
                await new.start()
            }
        }
    }

    private func save() async {
        errorMessage = nil
        guard let model, canSave else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            if let editing {
                try await model.save(editing.id, name: name, memberIds: selected)
                toasts.show("Changes saved", tone: .success, reduceMotion: reduceMotion)
                onSaved(editing.id)
            } else {
                let id = try await model.create(name: name, memberIds: selected)
                toasts.show("\(YourGroupsViewModel.cleanName(name)) created", tone: .success, reduceMotion: reduceMotion)
                onSaved(id)
            }
            didSave = true
            dismiss()
        } catch {
            errorMessage = "Couldn't save the list. Check your connection and try again."
        }
    }
}
