// LogInViewModel.swift
// Task A3 (Log in), owner: Sarah. "Welcome back": mobile number + password.
// The SMS code is the alternative ("Log in with a code") and the way to reset a password.

import Foundation
import Observation

@Observable
@MainActor
final class LogInViewModel {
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

    init(session: AppSession) {
        self.session = session
    }

    /// The 8 digits, for "Forgot password?" and "Log in with a code" (pre-filled there).
    var phoneDigits: String? {
        let d = PhoneFormat.digits(phone)
        return d.isEmpty ? nil : d
    }

    func isSelected(_ account: TestAccount) -> Bool {
        PhoneFormat.digits(phone) == account.phone
    }

    /// DEBUG test chips: fill in the sample account's number and test password.
    func choose(_ account: TestAccount) {
        phone = account.phone
        password = SampleAuthService.testPassword
    }

    /// Logs in. On success AppSession switches the app to Home.
    func logInTapped() async {
        guard PhoneFormat.isValidBahrainMobile(phone) else {
            phoneError = PhoneFormat.invalidMessage
            return
        }
        guard !password.isEmpty else {
            passwordError = "Enter your password"
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let userId = try await session.auth.signIn(phone: PhoneFormat.digits(phone), password: password)
            session.analytics.log(.login, ["method": "password"])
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
