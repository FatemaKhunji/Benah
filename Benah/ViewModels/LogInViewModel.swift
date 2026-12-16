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
    var email = "" { didSet { if oldValue != email { clearErrors() } } }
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
            await session.didSignIn(uid: userId)
        } catch {
            passwordError = error.localizedDescription
        }
    }

    private func clearErrors() {
        phoneError = nil
        passwordError = nil
    }
}
