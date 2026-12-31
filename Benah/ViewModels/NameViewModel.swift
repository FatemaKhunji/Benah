// NameViewModel.swift
// Task A2 (Register), owner: Sarah. The last steps for new users, after their number is
// verified by code. One question per screen (professional and calm):
//   step 1  "What's your name?"   first name + surname (both required), email (optional)
//   step 2  "Create a password"   8+ characters, a capital letter and a number
// An email is optional. If given, Benah sends a link to it; once opened, the user can also
// log in with that email and their password. It can be added later in Personal details.

import Foundation
import Observation

@Observable
@MainActor
final class NameViewModel {
    enum Step { case name, password }

    var firstName = "" { didSet { if oldValue != firstName { nameError = nil } } }
    var surname = "" { didSet { if oldValue != surname { nameError = nil } } }
    var email = "" { didSet { if oldValue != email { emailError = nil } } }
    var password = "" { didSet { if oldValue != password { passwordError = nil } } }

    private(set) var step: Step = .name
    private(set) var nameError: String?
    private(set) var emailError: String?
    /// Only for problems the checklist can't show (e.g. no internet).
    private(set) var passwordError: String?
    private(set) var isSaving = false
    /// Firebase wants the number checked again (the code was a while ago): the password
    /// page offers a new code instead of a dead end (29 Dec, Sarah). Name and password stay.
    private(set) var needsNewCode = false
    private(set) var isSendingCode = false
    /// The new code to check, shown in a sheet over the password page.
    var newCodeRequest: VerificationRequest?

    let userId: String
    let phone: String
    private let session: AppSession

    init(userId: String, phone: String, session: AppSession) {
        self.userId = userId
        self.phone = phone
        self.session = session
    }

    /// The initials while typing (e.g. two letters for first name + surname); "?" before anything is typed.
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
        guard !PersonName.isTooLong(first), !PersonName.isTooLong(last) else {
            nameError = "\(PersonName.tooLongText) for each name."
            return false
        }
        let typedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typedEmail.isEmpty || EmailFormat.isValid(typedEmail) else {
            emailError = AuthError.invalidEmail.errorDescription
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
        var user = AppUser(id: userId,
                           firstName: firstName.trimmingCharacters(in: .whitespaces),
                           surname: surname.trimmingCharacters(in: .whitespaces),
                           phone: phone)
        let loginEmail = EmailFormat.normalised(email)
        isSaving = true
        passwordError = nil
        needsNewCode = false
        defer { isSaving = false }
        do {
            // Password first: saving the profile switches the app to Home straight away.
            try await session.auth.setPassword(password)
            if !loginEmail.isEmpty {
                do {
                    try await session.setLoginEmail(loginEmail)
                    user.email = loginEmail
                } catch {
                    // e.g. the email belongs to another account: fix it on the first screen.
                    emailError = error.localizedDescription
                    step = .name
                    return
                }
            }
            // For "Log in with Face ID" next time, and the permissions screen this once.
            SavedLogin.save(phone: phone, password: password)
            session.isNewSignUp = true
            try await session.saveProfile(user)
            session.analytics.log(.signUp)
        } catch AuthError.needsFreshCode {
            needsNewCode = true
            passwordError = "For your security, we need to check your number again. We'll send you a new code."
        } catch {
            passwordError = error.localizedDescription
        }
    }

    /// Sends a code to the same number; the sheet opens with it.
    func sendNewCode() async {
        let digits = PhoneFormat.digits(phone)
        isSendingCode = true
        defer { isSendingCode = false }
        do {
            let id = try await session.auth.sendCode(toLocalNumber: digits)
            newCodeRequest = VerificationRequest(phone: digits, verificationId: id, purpose: .createAccount)
        } catch {
            passwordError = error.localizedDescription
        }
    }

    /// The new code was right (the number is signed in again): save the password now.
    func newCodeAccepted() async {
        newCodeRequest = nil
        await createAccount()
    }
}
