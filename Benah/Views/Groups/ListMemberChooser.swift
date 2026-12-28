// ListMemberChooser.swift
// Task H5 · Your lists (Sarah Aljannusani).
// Tapping a list in the people picker when it has more people than the places left,
// e.g. "Family · 5" with 3 places: instead of ticking the first 3, this sheet asks
// which 3.
//
//   ┌ Close            Family                       Done
//   │ Pick up to 3 · 2 picked
//   │ (AH) Ali Hasan                 ✓
//   │ (HM) Huda Mohamed              ✓
//   │ (NA) Noor Ahmed                ○   ← greyed once 3 are picked
//   └ …
//
// People from the list who are already ticked start ticked here, so opening it again
// lets you swap someone out.

import SwiftUI

/// What the sheet needs: the list, its people, and how many of them fit.
struct ListChoice: Identifiable {
    let listName: String
    let members: [String]
    /// The list's people that are ticked already.
    let alreadyPicked: Set<String>
    /// How many of the list's people can be ticked in total.
    let room: Int
    var id: String { listName }
}

struct ListMemberChooser: View {
    let choice: ListChoice
    /// The ticked people from this list when Done is tapped.
    let onDone: (Set<String>) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    private var names: MemberNames { MemberNames.shared }

    private var isFull: Bool { picked.count >= choice.room }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(choice.members, id: \.self) { id in
                        let isOn = picked.contains(id)
                        Button {
                            if isOn { picked.remove(id) } else if !isFull { picked.insert(id) }
                        } label: {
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
                                Spacer()
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .font(.title2)
                                    .foregroundStyle(isOn ? Color.benah.brandNavy : Color.benah.textTertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!isOn && isFull)
                        .opacity(!isOn && isFull ? 0.45 : 1)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                } header: {
                    Text("Pick up to \(choice.room) · \(picked.count) picked")
                } footer: {
                    Text("Only \(choice.room) of the \(choice.members.count) people on \(choice.listName) fit. Untick someone to choose someone else.")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .benahScreenBackground()
            .navigationTitle(choice.listName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        onDone(picked)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { picked = choice.alreadyPicked }
    }
}
