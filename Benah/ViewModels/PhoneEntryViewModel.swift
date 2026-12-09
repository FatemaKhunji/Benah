// PhoneEntryViewModel.swift
// Tasks A2/A3, owner: Sarah. "What's your mobile number?" before a code is sent:
// creating an account, logging in with a code, or resetting a password.

import Foundation
import Observation

@Observable
@MainActor
final class PhoneEntryViewModel {
    /// Shown as "3912 3456" while typing.
    var phone = "" {
        didSet {
            let formatted = PhoneFormat.typing(phone)
            if formatted != phone { phone = formatted }
            if error != nil, oldValue != phone { error = nil }
        }
    }
    private(set) var error: String?
    private(set) var isSending = false

    let purpose: CodePurpose
    private let auth: AuthService

    init(purpose: CodePurpose, prefill: String?, auth: AuthService) {
        self.purpose = purpose
        self.auth = auth
        if let prefill { phone = PhoneFormat.typing(prefill) }
    }

    var title: String {
        switch purpose {
        case .createAccount: "What's your\nmobile number?"
        case .logIn: "Log in with\na code"
        case .resetPassword: "Reset your\npassword"
        }
    }

    var hint: String {
        switch purpose {
        case .createAccount: "We'll text you a 6-digit code to confirm it's yours."
        case .logIn: "We'll text a 6-digit code to your number."
        case .resetPassword: "We'll text you a code to confirm it's you, then you can choose a new password."
        }
    }

    func isSelected(_ account: TestAccount) -> Bool {
        PhoneFormat.digits(phone) == account.phone
    }

    func choose(_ account: TestAccount) {
        phone = account.phone
    }

    /// Checks the number and sends the SMS code. Returns the code screen, or nil.
    func continueTapped() async -> AuthRoute? {
        guard PhoneFormat.isValidBahrainMobile(phone) else {
            error = PhoneFormat.invalidMessage
            return nil
        }
        let number = PhoneFormat.digits(phone)
        isSending = true
        defer { isSending = false }
        do {
            let verificationId = try await auth.sendCode(toLocalNumber: number)
            return .code(VerificationRequest(phone: number, verificationId: verificationId, purpose: purpose))
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }
}
