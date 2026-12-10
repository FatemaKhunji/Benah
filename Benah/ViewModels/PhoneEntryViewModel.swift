// PhoneEntryViewModel.swift
// Tasks A2/A3, owner: Sarah. "What's your mobile number?" before a code is sent:
// creating an account, logging in with a code, or resetting a password.

import Foundation
import Observation

@Observable
@MainActor
final class PhoneEntryViewModel {
    /// Shown as "3XXX XXXX" while typing.
    var phone = "" {
        didSet {
            let formatted = PhoneFormat.typing(phone)
            if formatted != phone { phone = formatted }
            if oldValue != phone {
                error = nil
                numberHasAccount = false
            }
        }
    }
    private(set) var error: String?
    private(set) var isSending = false
    /// Create account with a number that already has an account: the screen offers "Log in instead".
    private(set) var numberHasAccount = false

    let purpose: CodePurpose
    private let auth: AuthService
    private let store: DataStore?

    init(purpose: CodePurpose, prefill: String?, auth: AuthService, store: DataStore? = nil) {
        self.purpose = purpose
        self.auth = auth
        self.store = store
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


    /// Checks the number and sends the SMS code. Returns the code screen, or nil.
    func continueTapped() async -> AuthRoute? {
        guard PhoneFormat.isValidBahrainMobile(phone) else {
            error = PhoneFormat.invalidMessage
            return nil
        }
        let number = PhoneFormat.digits(phone)
        isSending = true
        defer { isSending = false }
        // Creating an account with a number that already has one: say so before any
        // robot check or SMS, and offer to log in instead.
        if purpose == .createAccount, await hasAccount(number) == true {
            error = Self.numberTakenMessage
            numberHasAccount = true
            return nil
        }
        do {
            let verificationId = try await auth.sendCode(toLocalNumber: number)
            return .code(VerificationRequest(phone: number, verificationId: verificationId, purpose: purpose))
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    static let numberTakenMessage = "An account with this number already exists. Log in instead."

    /// true / false when phoneIndex/{number} could be read; nil when it couldn't
    /// (no connection, or rules that don't allow it before sign-in): then the SMS
    /// goes as before and the code screen logs the existing account in.
    private func hasAccount(_ number: String) async -> Bool? {
        guard let store else { return nil }
        do {
            return try await store.get(PhoneIndexEntry.self, at: FirestorePath.phoneIndex(number)) != nil
        } catch {
            return nil
        }
    }
}
