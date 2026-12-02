// NameViewModel.swift
// Task A2 (Register), owner: Sarah. "Nice to meet you": the last step for new users,
// after their number is verified by code.
// Rules (from Figma Register-ValidationErrors): first name and surname required;
// email optional, but if typed it must look like name@example.com; a password
// (8+ characters, a letter and a number) as the backup way to log in.

import Foundation
import Observation

@Observable
@MainActor
final class NameViewModel {
    var firstName = "" { didSet { revalidate() } }
    var surname = "" { didSet { revalidate() } }
    var email = "" { didSet { revalidate() } }
    var password = "" { didSet { revalidate() } }

    private(set) var firstNameError: String?
    private(set) var surnameError: String?
    private(set) var emailError: String?
    private(set) var passwordError: String?
    private(set) var generalError: String?
    private(set) var isSaving = false

    let userId: String
    let phone: String
    private var hasTriedToSave = false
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

    var errorCount: Int {
        [firstNameError, surnameError, emailError, passwordError].compactMap { $0 }.count
    }

    /// Saves the profile. On success AppSession switches the app to Home.
    func saveTapped() async {
        hasTriedToSave = true
        revalidate()
        guard errorCount == 0 else { return }

        let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
        let user = AppUser(id: userId,
                           firstName: firstName.trimmingCharacters(in: .whitespaces),
                           surname: surname.trimmingCharacters(in: .whitespaces),
                           phone: phone,
                           email: trimmedEmail.isEmpty ? nil : trimmedEmail)
        isSaving = true
        generalError = nil
        defer { isSaving = false }
        do {
            // Password first: saving the profile switches the app to Home straight away.
            try await session.auth.setPassword(password)
            try await session.saveProfile(user)
            session.analytics.log(.signUp)
        } catch AuthError.weakPassword {
            passwordError = AuthError.weakPassword.errorDescription
        } catch {
            generalError = error.localizedDescription
        }
    }

    private func revalidate() {
        guard hasTriedToSave else { return }
        firstNameError = firstName.trimmingCharacters(in: .whitespaces).isEmpty ? "First name is required" : nil
        surnameError = surname.trimmingCharacters(in: .whitespaces).isEmpty ? "Surname is required" : nil
        let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
        emailError = trimmedEmail.isEmpty || EmailFormat.isValid(trimmedEmail)
            ? nil : "Enter a valid email, e.g. name@example.com"
        passwordError = PasswordRules.isValid(password)
            ? nil : "Your password needs at least 8 characters, with a letter and a number."
    }
}
