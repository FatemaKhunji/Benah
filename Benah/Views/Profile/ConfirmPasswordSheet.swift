// ConfirmPasswordSheet.swift
// The "Confirm your password" pop-up on Personal details. It looks like a normal alert,
// but it stays open after a wrong password so it can say what went wrong and let the
// person try again (up to 5 times).
//
// 📘 Learning note: why not a system alert
// A system alert always closes when a button is tapped, so it can't stay open to say
// "wrong password, try again". This pop-up is drawn by us, so we decide when it closes.

import SwiftUI

struct ConfirmPasswordSheet: View {
    let viewModel: PersonalDetailsViewModel
    let onSaved: () -> Void

    @State private var password = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack(spacing: Space.s12) {
                Text("Confirm your password")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Text("For your security, type your password to change your email.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.center)

                SecureField("Password", text: $password)
                    .focused($focused)
                    .submitLabel(.continue)
                    .onSubmit { Task { await submit() } }
                    .padding(.horizontal, Space.s16)
                    .frame(height: 44)
                    .background(Color.black.opacity(0.06), in: Capsule())

                if let error = viewModel.passwordError {
                    Text(error)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: Space.s12) {
                    Button("Cancel") { viewModel.askForPassword = false }
                        .buttonStyle(.benah(.secondary))
                    Button("Continue") { Task { await submit() } }
                        .buttonStyle(.benah(.primary))
                        .disabled(password.isEmpty || busy)
                }
            }
            .padding(Space.s20)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, Space.s20)
        }
        .onAppear { focused = true }
    }

    private func submit() async {
        guard !password.isEmpty, !busy else { return }
        busy = true
        let typed = password
        password = ""
        let saved = await viewModel.confirmPassword(typed)
        busy = false
        if saved { onSaved() }
    }
}
