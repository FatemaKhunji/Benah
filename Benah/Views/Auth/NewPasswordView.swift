// NewPasswordView.swift
// Task A3, owner: Sarah. Forgot password → code → "Choose a new password" → Home.
// The code has already proved it's the owner of the number, so the app is allowed to
// change the password (Firebase requires that recent check too).
// Also used after "Forgot PIN?" by someone already signed in (ResetPasswordFlow): then
// `onSaved` decides what happens next, instead of logging in.

import Observation
import SwiftUI

@Observable
@MainActor
final class NewPasswordViewModel {
    var password = "" { didSet { if oldValue != password { error = nil } } }
    private(set) var error: String?
    private(set) var isSaving = false

    let userId: String
    /// Already signed in: only the password changes.
    let alreadySignedIn: Bool
    private let session: AppSession

    init(userId: String, session: AppSession, alreadySignedIn: Bool = false) {
        self.userId = userId
        self.session = session
        self.alreadySignedIn = alreadySignedIn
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
            // Signed in already: Face ID log in is only updated if this phone uses it.
            if let phone = session.auth.currentPhoneNumber, !alreadySignedIn || SavedLogin.phone != nil {
                SavedLogin.save(phone: phone, password: password)
            }
            if !alreadySignedIn { await session.didSignIn(uid: userId) }
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

struct NewPasswordView: View {
    /// Set when the person is already signed in; called once the new password is saved.
    private let onSaved: (() -> Void)?

    @State private var model: NewPasswordViewModel
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(userId: String, session: AppSession, onSaved: (() -> Void)? = nil) {
        self.onSaved = onSaved
        _model = State(initialValue: NewPasswordViewModel(userId: userId, session: session,
                                                          alreadySignedIn: onSaved != nil))
    }

    var body: some View {
        AuthScaffold(showsBack: onSaved != nil, content: {
            AuthTitle(title: "Choose a new password",
                      subtitle: "Your number is verified. Pick a password you haven't used before.")
                .padding(.top, Space.s8)

            PasswordField(label: "New password", text: $model.password, error: model.error,
                          showsRules: true, contentType: .newPassword)
                .submitLabel(.done)
                .onSubmit(save)
        }, actions: {
            Button(action: save) {
                if model.isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text(onSaved == nil ? "Save and log in" : "Save password") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isSaving)
        })
    }

    private func save() {
        Task {
            if await model.saveTapped() {
                toasts.show("Password changed", tone: .success, reduceMotion: reduceMotion)
                onSaved?()
            }
        }
    }
}
