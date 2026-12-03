// InvitePeople.swift
// "Who is invited?" (LInviteMembers, InviteMembers-HudaAdded) and the sheet for
// adding people from "Your people" or a saved group.

import SwiftUI

/// Picks people from "Your people" and saved groups. Calls `onAdd` with
/// userId → the line shown under their name ("From Ahmed family", "Contact · just added").
struct AddPeopleSheet: View {
    /// People already in the list (they are hidden here).
    let excluded: Set<String>
    let onAdd: ([(id: String, source: String)]) -> Void

    @Environment(LammahFeed.self) private var feed
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var picked: [String: String] = [:]

    private var candidates: [Person] {
        feed.people
            .filter { $0.userId != nil && !excluded.contains($0.userId ?? "") && $0.userId != feed.currentUserId }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
            .sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    BenahTextField(label: "Search", text: $search, placeholder: "Name")

                    if !feed.savedGroups.isEmpty && search.isEmpty {
                        OverlineLabel("Saved groups")
                        CardList(items: feed.savedGroups) { group in
                            Button { addGroup(group) } label: {
                                HStack(spacing: Space.s12) {
                                    IconTile(icon: .users, tint: Color.benah.brandNavyTint, color: Color.benah.brandNavy)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(group.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                                        Text("\(group.personIds.count) people").benahFont(.caption)
                                            .foregroundStyle(Color.benah.textSecondary)
                                    }
                                    Spacer()
                                    Text("Add all").benahFont(.labelM).foregroundStyle(Color.benah.brandNavy)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    OverlineLabel("Your people")
                    if candidates.isEmpty {
                        Text(feed.people.isEmpty ? "You haven't added anyone to Your people yet." : "Everyone is already in the list.")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    } else {
                        CardList(items: candidates) { person in
                            let id = person.userId ?? person.id
                            Button { toggle(id) } label: {
                                PersonRow(initials: person.initials, name: person.name, subtitle: person.detail) {
                                    CheckboxView(isChecked: .constant(picked[id] != nil))
                                        .allowsHitTesting(false)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(Space.s20)
            }
            .benahScreenBackground()
            .navigationTitle("Add people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add (\(picked.count))") {
                        onAdd(picked.map { (id: $0.key, source: $0.value) })
                        dismiss()
                    }
                    .disabled(picked.isEmpty)
                }
            }
        }
    }

    private func toggle(_ id: String) {
        if picked[id] != nil { picked[id] = nil } else { picked[id] = "Contact · just added" }
    }

    private func addGroup(_ group: SavedGroup) {
        // Saved groups store person ids; turn them into account ids.
        for personId in group.personIds {
            let person = feed.people.first { $0.id == personId }
            guard let id = person?.userId, !excluded.contains(id), id != feed.currentUserId else { continue }
            picked[id] = "From \(group.name)"
        }
    }
}

/// The list part of "Who is invited?", shared by the create flow and Participants.
struct InviteeList: View {
    let ids: [String]
    @Binding var selected: Set<String>
    let sources: [String: String]
    let onAddPeople: () -> Void

    @Environment(LammahFeed.self) private var feed

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ids, id: \.self) { id in
                Button {
                    if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
                } label: {
                    PersonRow(initials: feed.initials(id), name: feed.name(id), subtitle: sources[id]) {
                        CheckboxView(isChecked: .constant(selected.contains(id)))
                            .allowsHitTesting(false)
                    }
                    .padding(.vertical, Space.s12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(selected.contains(id) ? "Invited" : "Not invited")
                Divider()
            }
            Button(action: onAddPeople) {
                HStack(spacing: Space.s12) {
                    IconTile(icon: .plus, tint: Color.benah.bgSunken, color: Color.benah.brandNavy)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add people").benahFont(.bodyMStrong).foregroundStyle(Color.benah.brandNavy)
                        Text("Search contacts or a saved group").benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer()
                }
                .padding(.vertical, Space.s12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Space.s16)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .elevation(.card)
    }
}

/// "6 people will be invited · Everyone accepts or declines their own invitation…"
struct InviteCountBanner: View {
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(count == 1 ? "1 person will be invited" : "\(count) people will be invited")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.lammah)
            Text("Everyone accepts or declines their own invitation before taking part.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.lammahTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
}
