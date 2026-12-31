// QattahParticipantsCard.swift
// "Participants" on the New Qattah page: how many, and everyone's circle.
// Tapping Add opens the sheet with the mobile-number field and contacts, where
// people can also be removed.

import SwiftUI

struct QattahParticipantsCard: View {
    let viewModel: QattahSetupViewModel

    @State private var addingPeople = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            QattahCardTitle(title: "Participants", count: viewModel.participantIds.count)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Space.s12) {
                    ForEach(viewModel.participantIds, id: \.self) { person($0) }
                    addCircle
                }
            }
            .scrollIndicators(.hidden)

            if let error = viewModel.peopleError {
                QattahFieldError(text: error)
            } else {
                Text("You're always included.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .benahCard()
        .qattahErrorBorder(viewModel.peopleError != nil, radius: Radius.lg)
        .sheet(isPresented: $addingPeople) { AddPeopleSheet(viewModel: viewModel) }
    }

    private func person(_ id: String) -> some View {
        let isHost = id == viewModel.hostId
        return VStack(spacing: Space.s4) {
            if isHost {
                BenahIconView(.user, size: 20)
                    .foregroundStyle(Color.benah.qattah)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.qattahTint, in: Circle())
            } else {
                AvatarView(initials: viewModel.name(for: id).initials)
            }
            Text(isHost ? "You" : String(viewModel.name(for: id).split(separator: " ").first ?? "Member"))
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
                .nameUnderPicture()
        }
        .frame(width: 60)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(viewModel.name(for: id))
    }

    private var addCircle: some View {
        Button { addingPeople = true } label: {
            VStack(spacing: Space.s4) {
                BenahIconView(.plus, size: 16)
                    .foregroundStyle(Color.benah.qattah)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.bgCanvas, in: Circle())
                    .overlay { Circle().strokeBorder(Color.benah.borderDefault) }
                Text("Add")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .frame(width: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add people")
    }
}

/// The mobile-number field, contacts button and the people added so far.
private struct AddPeopleSheet: View {
    let viewModel: QattahSetupViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var search = ContactSearch()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s12) {
                    QattahAddPeople(viewModel: viewModel, search: search)
                    Text("Only people with a Benah account can be added.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .padding(Space.s20)
            }
            .contactSuggestions(search)
            .benahScreenBackground()
            .navigationTitle("Add people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            // Contacts only gives ids: read the names so the list isn't "Member".
            .task(id: viewModel.selectedIds) { await viewModel.loadNames() }
        }
        .presentationDetents([.medium, .large])
    }
}
