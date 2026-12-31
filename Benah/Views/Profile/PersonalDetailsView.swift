// PersonalDetailsView.swift
// Profile → Personal details (Figma: EditProfile).
// First name, surname and email can be changed. The mobile number is how you sign in,
// so it is shown but locked. Save is at the top right; going back with unsaved
// changes asks "Discard changes?".

import SwiftUI

struct PersonalDetailsView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: PersonalDetailsViewModel?
    @State private var confirmDiscard = false
    var body: some View {
        Group {
            if let viewModel {
                form(viewModel)
            } else {
                Color.clear
            }
        }
        .benahScreenBackground()
        .navigationTitle("Personal details")
        .navigationBarTitleDisplayMode(.inline)
        // Our own Back only while there is something to lose: hiding the system's also stops
        // the slide from the edge, which would skip the question.
        .navigationBarBackButtonHidden(hasChanges)
        .toolbar {
            if hasChanges {
                ToolbarItem(placement: .topBarLeading) {
                    Button { confirmDiscard = true } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Back")
                        .confirmationDialog("Discard changes?", isPresented: $confirmDiscard,
                                            titleVisibility: .visible) {
                            Button("Discard changes", role: .destructive) { dismiss() }
                            Button("Keep editing") {}
                        } message: {
                            Text("Your changes haven't been saved.")
                        }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { if let viewModel { save(viewModel) } }
                    .disabled(viewModel.map { $0.isSaving || !$0.hasChanges } ?? true)
            }
        }
        .trackScreen("PersonalDetails")
        .task { await session.refreshEmailStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await session.refreshEmailStatus() } }
        }
        .overlay {
            if let viewModel, viewModel.askForPassword {
                ConfirmPasswordSheet(viewModel: viewModel) {
                    toasts.show("Details saved", reduceMotion: reduceMotion)
                    dismiss()
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: viewModel?.askForPassword)
        .onAppear {
            if viewModel == nil { viewModel = PersonalDetailsViewModel(session: session) }
        }
    }

    private var hasChanges: Bool { viewModel?.hasChanges == true }

    private func form(_ viewModel: PersonalDetailsViewModel) -> some View {
        @Bindable var viewModel = viewModel
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                AvatarView(initials: "\(viewModel.firstName.prefix(1))\(viewModel.surname.prefix(1))".uppercased(),
                           tone: .navy, size: .large)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, Space.s8)

                BenahTextField(label: "First name", text: $viewModel.firstName, isRequired: true,
                               error: viewModel.firstNameError ?? (viewModel.firstNameRejected ? "Please use letters only, no numbers or symbols" : nil),
                               typingLimit: viewModel.firstNameLimit)
                BenahTextField(label: "Surname", text: $viewModel.surname, isRequired: true,
                               error: viewModel.surnameError ?? (viewModel.surnameRejected ? "Please use letters only, no numbers or symbols" : nil),
                               typingLimit: viewModel.surnameLimit)
                BenahTextField(label: "Mobile number", text: .constant(viewModel.formattedPhone),
                               helper: "Used to sign in")
                    .disabled(true)
                BenahTextField(label: "Email (optional)", text: $viewModel.email,
                               placeholder: "name@example.com",
                               helper: viewModel.emailHelper,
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
    }

    private func save(_ viewModel: PersonalDetailsViewModel) {
        guard viewModel.hasChanges else { dismiss(); return }
        Task {
            if await viewModel.save() {
                toasts.show("Details saved", reduceMotion: reduceMotion)
                dismiss()
            }
        }
    }
}
