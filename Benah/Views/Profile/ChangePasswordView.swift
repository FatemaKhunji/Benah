// ChangePasswordView.swift
// Profile → Privacy & security → Change password.
// Asks for the current password first (that also counts as a fresh login, which Firebase
// requires before a password can change), then saves the new one.
//
// 📘 Learning note: why sign in again?
// Changing a password is a sensitive action. Firebase refuses it unless the person logged
// in very recently, so we log in with the current password right before. A wrong current
// password stops here, and nothing is changed.

import SwiftUI

struct ChangePasswordView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var current = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var currentError: String?
    @State private var errorMessage: String?
    @State private var isSaving = false

    private var sameError: String? {
        !newPassword.isEmpty && newPassword == current ? "Choose a different password from your current one." : nil
    }

    private var confirmError: String? {
        confirm.isEmpty || confirm == newPassword ? nil : "The passwords don't match."
    }

    private var canSave: Bool {
        !current.isEmpty && PasswordRules.isValid(newPassword)
            && newPassword == confirm && newPassword != current && !isSaving
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                PasswordField(label: "Current password", text: $current, error: currentError,
                              placeholder: "Enter your current password")
                PasswordField(label: "New password", text: $newPassword, error: sameError,
                              showsRules: true, contentType: .newPassword,
                              placeholder: "Enter a new password")
                PasswordField(label: "Confirm new password", text: $confirm, error: confirmError,
                              contentType: .newPassword, placeholder: "Enter it again")

                if let errorMessage {
                    Text(errorMessage)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                }
            }
            .padding(Space.s20)
            .padding(.bottom, 80) // room for the floating tab bar
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .benahScreenBackground()
        .navigationTitle("Change password")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Change password")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? "Saving…" : "Save") { Task { await save() } }
                    .disabled(!canSave)
            }
        }
        .onChange(of: current) { _, _ in currentError = nil }
    }

    private func save() async {
        guard let phone = session.currentUser?.phone else { return }
        isSaving = true
        defer { isSaving = false }
        currentError = nil
        errorMessage = nil

        // 1. Check the current password (this is also the fresh login Firebase wants).
        do {
            _ = try await session.logIn(phone: phone, password: current)
        } catch AuthError.wrongPassword {
            currentError = "That isn't your current password."
            return
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        // 2. Save the new password, and keep Face ID log in working with it.
        do {
            try await session.auth.setPassword(newPassword)
            if SavedLogin.phone != nil { SavedLogin.save(phone: phone, password: newPassword) }
            toasts.show("Password changed")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
