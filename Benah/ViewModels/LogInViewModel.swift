// LogInViewModel.swift
// Task A3 (Log in), owner: Sarah. "Welcome back": mobile number + password, or email +
// password for users who added an email (switch with "Use email instead").
// The SMS code is the alternative ("Log in with a code") and the way to reset a password.

import Foundation
import Observation

@Observable
@MainActor
final class LogInViewModel {
    enum Method { case phone, email }

    private(set) var method: Method = .phone
    var email = "" { didSet { if oldValue != email { clearErrors(); resetSentTo = nil } } }
    var phone = "" {
        didSet {
            let formatted = PhoneFormat.typing(phone)
            if formatted != phone { phone = formatted }
            if oldValue != phone { clearErrors() }
        }
    }
    var password = "" { didSet { if oldValue != password { clearErrors() } } }

    private(set) var phoneError: String?
    private(set) var passwordError: String?
    private(set) var isWorking = false
    /// The address a reset link was just sent to ("Forgot your password?" with email).
    private(set) var resetSentTo: String?
    /// Logged in, but the password is weaker than Benah's rules (Firebase's reset-link page
    /// only asks for 6 characters): the screen goes to "Choose a stronger password".
    private(set) var needsStrongerPassword: String?

    private let session: AppSession

    init(session: AppSession, prefill: String? = nil) {
        self.session = session
        if let prefill { phone = PhoneFormat.typing(prefill) }
    }

    /// The 8 digits, for "Forgot password?" and "Log in with a code" (pre-filled there).
    var phoneDigits: String? {
        let d = PhoneFormat.digits(phone)
        return d.isEmpty ? nil : d
    }


    func toggleMethod() {
        method = method == .phone ? .email : .phone
        resetSentTo = nil
        clearErrors()
    }

    /// Logs in. On success AppSession switches the app to Home.
    func logInTapped() async {
        switch method {
        case .phone:
            guard PhoneFormat.isValidBahrainMobile(phone) else {
                phoneError = PhoneFormat.invalidMessage
                return
            }
        case .email:
            guard EmailFormat.isValid(email) else {
                phoneError = AuthError.invalidEmail.errorDescription
                return
            }
        }
        guard !password.isEmpty else {
            passwordError = "Enter your password"
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let userId = switch method {
            case .phone: try await session.logIn(phone: phone, password: password)
            case .email: try await session.logIn(email: email, password: password)
            }
            session.analytics.log(.login, ["method": method == .phone ? "password" : "email"])
            // Logged in, but too weak a password: choose a stronger one before going in.
            guard PasswordRules.isValid(password) else {
                needsStrongerPassword = userId
                return
            }
            if method == .phone { SavedLogin.save(phone: phone, password: password) }
            await session.didSignIn(uid: userId)
            if method == .email, let phone = session.currentUser?.phone {
                SavedLogin.save(phone: phone, password: password)
            }
        } catch {
            passwordError = error.localizedDescription
        }
    }

    // MARK: - Face ID log in

    /// The number Face ID logs in as, when Face ID is on and a login is saved on this phone.
    var faceIDPhone: String? {
        guard SavedLogin.isFaceIDOn, BiometricService.isAvailable else { return nil }
        return SavedLogin.phone
    }

    /// Face ID check, then logs in with the number + password saved on this phone.
    func logInWithFaceID() async {
        guard let saved = SavedLogin.load(), !isWorking else { return }
        guard await BiometricService.authenticate(reason: "Log in to Benah.") else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let userId = try await session.logIn(phone: saved.phone, password: saved.password)
            session.analytics.log(.login, ["method": "faceID"])
            guard PasswordRules.isValid(saved.password) else {
                needsStrongerPassword = userId
                return
            }
            await session.didSignIn(uid: userId)
        } catch {
            // e.g. the password was changed on another phone: type it once more.
            SavedLogin.clear()
            phone = PhoneFormat.typing(saved.phone)
            passwordError = "Enter your password to log in. Face ID will work again after that."
        }
    }

    /// "Forgot your password?" while logging in with email: emails a reset link.
    /// (With a mobile number, the screen goes to the SMS code steps instead.)
    func emailResetTapped() async {
        guard EmailFormat.isValid(email) else {
            phoneError = AuthError.invalidEmail.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.sendPasswordReset(email: email)
            resetSentTo = EmailFormat.normalised(email)
        } catch {
            phoneError = error.localizedDescription
        }
    }

    private func clearErrors() {
        phoneError = nil
        passwordError = nil
    }
}
