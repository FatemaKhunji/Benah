// PersonalDetailsView.swift
// Profile → Personal details (Figma: EditProfile).
// First name, surname and email can be changed. The mobile number is how you sign in,
// so it is shown but locked.

import SwiftUI

struct PersonalDetailsView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: PersonalDetailsViewModel?

    var body: some View {
        Group {
            if let viewModel {
                form(viewModel)
            }
        }
        .benahScreenBackground()
        .navigationTitle("Personal details")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("PersonalDetails")
        .onAppear {
            if viewModel == nil { viewModel = PersonalDetailsViewModel(session: session) }
        }
    }

    private func form(_ viewModel: PersonalDetailsViewModel) -> some View {
        @Bindable var viewModel = viewModel
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                AvatarView(initials: "\(viewModel.firstName.prefix(1))\(viewModel.surname.prefix(1))".uppercased(),
                           tone: .navy, size: .large)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, Space.s8)

                BenahTextField(label: "First name", text: $viewModel.firstName, isRequired: true,
                               error: viewModel.firstNameError, textContentType: .givenName)
                BenahTextField(label: "Surname", text: $viewModel.surname, isRequired: true,
                               error: viewModel.surnameError, textContentType: .familyName)
                BenahTextField(label: "Mobile number", text: .constant(viewModel.formattedPhone),
                               helper: "You sign in with this number, so it can't be changed here.")
                    .disabled(true)
                BenahTextField(label: "Email (optional)", text: $viewModel.email,
                               placeholder: "name@example.com",
                               helper: viewModel.emailChanged && !viewModel.email.isEmpty
                                   ? "We'll ask you to verify the new email." : nil,
                               error: viewModel.emailError,
                               keyboard: .emailAddress, textContentType: .emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                if let error = viewModel.errorMessage {
                    Text(error)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                }
            }
            .padding(Space.s20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button(viewModel.isSaving ? "Saving…" : "Save changes") { save(viewModel) }
                .buttonStyle(.benah(.primary))
                .disabled(viewModel.isSaving || !viewModel.hasChanges)
                .padding(.horizontal, Space.s20)
                .padding(.vertical, Space.s12)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(Color.benah.bgCanvas.ignoresSafeArea())
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(viewModel) }
                    .disabled(viewModel.isSaving || !viewModel.hasChanges)
            }
        }
    }

    private func save(_ viewModel: PersonalDetailsViewModel) {
        Task {
            if await viewModel.save() {
                toasts.show("Details saved", reduceMotion: reduceMotion)
                dismiss()
            }
        }
    }
}

#Preview {
    NavigationStack { PersonalDetailsView() }
        .environment(AppSession.preview)
        .environment(ToastCenter())
}
