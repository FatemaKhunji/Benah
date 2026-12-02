// NameViewModel.swift
// Task A2 (Register), owner: Sarah. The last steps for new users, after their number is
// verified by code. One question per screen (professional and calm):
//   step 1  "What's your name?"   first name + surname (both required)
//   step 2  "Create a password"   8+ characters, a letter and a number
// Email is optional contact info and lives in Profile & settings (task A5), so sign-up
// stays short.

import Foundation
import Observation

@Observable
@MainActor
final class NameViewModel {
    enum Step { case name, password }

    var firstName = "" { didSet { if oldValue != firstName { nameError = nil } } }
    var surname = "" { didSet { if oldValue != surname { nameError = nil } } }
    var password = "" { didSet { if oldValue != password { passwordError = nil } } }

    private(set) var step: Step = .name
    private(set) var nameError: String?
    /// Only for problems the checklist can't show (e.g. no internet).
    private(set) var passwordError: String?
    private(set) var isSaving = false

    let userId: String
    let phone: String
    private let session: AppSession

    init(userId: String, phone: String, session: AppSession) {
        self.userId = userId
        self.phone = phone
        self.session = session
    }

    /// "FA" while typing "Fatima Ahmed"; "?" before anything is typed.
    var initials: String {
        let letters = [firstName, surname].compactMap { $0.trimmingCharacters(in: .whitespaces).first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    var isPasswordValid: Bool { PasswordRules.isValid(password) }

    /// 0.66 on the name step, 1.0 on the password step (the code was step 1 of 3).
    var progress: Double { step == .name ? 2.0 / 3.0 : 1.0 }

    /// Step 1 → 2.
    func continueFromName() -> Bool {
        let first = firstName.trimmingCharacters(in: .whitespaces)
        let last = surname.trimmingCharacters(in: .whitespaces)
        guard !first.isEmpty, !last.isEmpty else {
            nameError = first.isEmpty && last.isEmpty ? "Enter your first name and surname."
                      : first.isEmpty ? "Enter your first name." : "Enter your surname."
            return false
        }
        step = .password
        return true
    }

    func backToName() { step = .name }

    /// Step 2: saves the password and the profile. On success AppSession switches to Home.
    func createAccount() async {
        // The checklist above the button already shows what's missing.
        guard isPasswordValid else { return }
        let user = AppUser(id: userId,
                           firstName: firstName.trimmingCharacters(in: .whitespaces),
                           surname: surname.trimmingCharacters(in: .whitespaces),
                           phone: phone)
        isSaving = true
        passwordError = nil
        defer { isSaving = false }
        do {
            // Password first: saving the profile switches the app to Home straight away.
            try await session.auth.setPassword(password)
            try await session.saveProfile(user)
            session.analytics.log(.signUp)
        } catch {
            passwordError = error.localizedDescription
        }
    }
}
