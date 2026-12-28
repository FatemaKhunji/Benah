// NewPasswordView.swift
// Task A3, owner: Sarah. Forgot password → code → "Choose a new password" → Home.
// Also after logging in with a weak password (e.g. one set on Firebase's reset-link page,
// which only asks for 6 characters): "Choose a stronger password" before going in.
// The code has already proved it's the owner of the number, so the app is allowed to
// change the password (Firebase requires that recent check too).

import Observation
import SwiftUI

@Observable
@MainActor
final class NewPasswordViewModel {
    var password = "" { didSet { if oldValue != password { error = nil } } }
    private(set) var error: String?
    private(set) var isSaving = false

    let userId: String
    private let session: AppSession

    init(userId: String, session: AppSession) {
        self.userId = userId
        self.session = session
    }

    /// Saves the new password, then logs in (AppSession switches the app to Home).
    /// Returns true on success, so the view can show "Password changed".
    func saveTapped() async -> Bool {
        guard PasswordRules.isValid(password) else {
            error = "Your password needs at least 8 characters, with a capital letter and a number."
            return false
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await session.auth.setPassword(password)
            if let phone = session.auth.currentPhoneNumber { SavedLogin.save(phone: phone, password: password) }
            await session.didSignIn(uid: userId)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

struct NewPasswordView: View {
    @State private var model: NewPasswordViewModel
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let isStrongerPassword: Bool

    init(userId: String, session: AppSession, isStrongerPassword: Bool = false) {
        self.isStrongerPassword = isStrongerPassword
        _model = State(initialValue: NewPasswordViewModel(userId: userId, session: session))
    }

    var body: some View {
        AuthScaffold(showsBack: false, content: {
            AuthTitle(title: isStrongerPassword ? "Choose a stronger password" : "Choose a new password",
                      subtitle: isStrongerPassword
                        ? "Your password is too easy to guess. Benah passwords need at least 8 characters, a capital letter and a number."
                        : "Your number is verified. Pick a password you haven't used before.")
                .padding(.top, Space.s8)

            PasswordField(label: "New password", text: $model.password, error: model.error,
                          showsRules: true, contentType: .newPassword)
                .submitLabel(.done)
                .onSubmit(save)
        }, actions: {
            Button(action: save) {
                if model.isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Save and log in") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isSaving)
        })
    }

    private func save() {
        Task {
            if await model.saveTapped() {
                toasts.show("Password changed", tone: .success, reduceMotion: reduceMotion)
            }
        }
    }
}
