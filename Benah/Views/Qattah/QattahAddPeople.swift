// QattahAddPeople.swift
// Choosing the people of a Qattah, in New Qattah (AddPeopleSheet) and in Edit people: the same
// PeoplePicker as Jam'iya and Lammah. Only people who already have a Benah account can be ticked.

import SwiftUI

struct QattahAddPeople<Details: View>: View {
    @Bindable var viewModel: QattahSetupViewModel
    /// The message with the join code, when this Qattah has one.
    var shareText: String? = nil
    /// Amounts, notes and errors. Above the contacts: nobody would find them below a long list.
    @ViewBuilder var details: Details

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack(alignment: .firstTextBaseline) {
                Text("People")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s8)
                Text("\(viewModel.selectedIds.count) picked")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            details
            PeoplePicker(selected: $viewModel.selectedIds, module: .qattah, placesLeft: Qattah.maximumPeople - 1,
                         shareText: shareText, showsMe: true, fullNames: true, hasJoinCode: shareText != nil)
        }
        // The picker only gives ids: the names are for the circles and the amounts.
        .task(id: viewModel.selectedIds) { await viewModel.loadNames() }
    }
}
