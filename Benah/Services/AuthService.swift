// AuthService.swift
// Logging in: mobile number + SMS code, with a password as the backup.
// Tasks A2–A4, owner: Sarah.
//
// 📘 Learning note: how phone sign-in works
//  1. The app sends the number to Firebase → Firebase answers with a
//     "verification id" (a ticket saying "a code was sent for this number").
//  2. The user types the code → the app sends ticket + code to Firebase.
//  3. If they match, Firebase signs the user in and gives them a user id (uid).
//     That uid is the key of their document: users/{uid}.
//
// 📘 Learning note: passwords without an email
// Firebase ties passwords to an email address, but in Benah email is optional. So each
// account gets a hidden login address made from the number, e.g.
// "97339123456@phone.benah.app", linked to the SAME account as the phone number.
// Users never see it; they only type their number and password.
//
// 📘 Learning note: logging in with email
// Adding an email (at sign-up or in Personal details) asks Firebase to send a link to it.
// When the user taps the link, Firebase swaps the hidden address for the real one, so
// "email + password" works. A small lookup, loginEmails/{number} → email, lets
// "number + password" keep working afterwards (see AppSession.logIn(phone:password:)).
//
// 💸 Codes: Firebase creates a new random code for every real number, but sending real
// SMS needs the paid Blaze plan (billed per SMS). Firebase *test* numbers (console →
// Authentication → Phone → Phone numbers for testing) never send an SMS and use the
// code you chose there.
//
// Firebase console: turn on BOTH sign-in methods, Phone and Email/Password.

import Foundation
import FirebaseAuth
import UIKit

protocol AuthService: AnyObject, Sendable {
    /// The signed-in user's id, or nil.
    var currentUserId: String? { get }
    /// The signed-in user's mobile number, 8 digits without +973 (nil if signed out).
    var currentPhoneNumber: String? { get }

    /// Code step 1: send a code to a Bahrain number like "39123456". Returns the verification id.
    func sendCode(toLocalNumber number: String) async throws -> String
    /// Code step 2: check the code. Signs in and returns the user id.
    func verify(code: String, verificationId: String) async throws -> String

    /// Logs in with mobile number + password (the hidden address). Returns the user id.
    func signIn(phone: String, password: String) async throws -> String
    /// Logs in with a real email + password (after its link was opened). Returns the user id.
    func signIn(email: String, password: String) async throws -> String
    /// Sends a link to `email`. Once the user taps it, the email logs in with their password.
    func requestLoginEmail(_ email: String) async throws
    /// The real email the account logs in with (verified), or nil. Checks with the server.
    func verifiedLoginEmail() async -> String?
    /// Creates or changes the password of the signed-in user (after a code check).
    func setPassword(_ password: String) async throws
    /// Emails a "reset your password" link. Used by "Forgot your password?" when logging in
    /// with email (staff, and members who added an email). Firebase sends nothing if no
    /// account uses the address, and never says which, so nobody can test addresses.
    func sendPasswordReset(toEmail email: String) async throws

    func signOut() throws
    /// Removes the signed-in user's login for good (Delete account). Needs a recent sign-in.
    func deleteCurrentUser() async throws
}

enum AuthError: LocalizedError {
    case invalidCode, expiredCode, tooManyAttempts, invalidNumber
    case wrongPassword, wrongEmailPassword, weakPassword, needsFreshCode, emailInUse, invalidEmail
    case smsLimitReached, checkCancelled, appCheckFailed, noConnection
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .invalidCode: "That code isn't right."
        case .expiredCode: "This code has expired. Ask for a new one."
        case .tooManyAttempts: "Too many attempts."
        case .invalidNumber: "Enter a valid Bahrain mobile number."
        case .wrongPassword: "That number and password don't match."
        case .wrongEmailPassword: "That email and password don't match. If you just added this email, open the link we sent you first."
        case .emailInUse: "This email is already used by another Benah account."
        case .invalidEmail: "Enter an email like name@example.com"
        case .weakPassword: "Choose a stronger password: at least 8 characters, with letters and numbers."
        case .needsFreshCode: "For your security, verify your number with a new code first."
        case .smsLimitReached: "We can't send more codes right now."
        case .checkCancelled: "The security check was closed."
        case .appCheckFailed: "We couldn't confirm this request came from Benah."
        case .noConnection: "No internet connection."
        case .unknown(let message): message
        }
    }
}

/// Password rules shown on the Create password and New password screens.
enum PasswordRules {
    static let minimumLength = 8

    static func hasLength(_ p: String) -> Bool { p.count >= minimumLength }
    static func hasLetter(_ p: String) -> Bool { p.contains(where: \.isLetter) }
    static func hasUppercase(_ p: String) -> Bool { p.contains(where: \.isUppercase) }
    static func hasNumber(_ p: String) -> Bool { p.contains(where: \.isNumber) }
    static func isValid(_ p: String) -> Bool { hasLength(p) && hasUppercase(p) && hasNumber(p) }
}

// MARK: - Firebase

final class FirebaseAuthService: AuthService, @unchecked Sendable {
    // Made before Firebase has started (see `AppEnvironment.startFirebase()`),
    // so nothing here may touch `Auth.auth()` yet. AppDelegate turns on the
    // test-number setting once Firebase is running.
    init() {}

    var currentUserId: String? { Auth.auth().currentUser?.uid }

    /// Firebase stores "+97339123456"; the app uses the 8 local digits.
    var currentPhoneNumber: String? {
        Auth.auth().currentUser?.phoneNumber.map { PhoneFormat.digits($0) }
    }

    /// The hidden login address for a number (see the learning note at the top).
    static func loginEmail(for phone: String) -> String {
        "973\(PhoneFormat.digits(phone))@phone.benah.app"
    }

    func sendCode(toLocalNumber number: String) async throws -> String {
        let digits = number.filter(\.isNumber)
        guard digits.count == 8 else { throw AuthError.invalidNumber }
        do {
            // The reCAPTCHA page (used when there is no silent push) opens over whatever is
            // on screen, so it also works from a sheet.
            let presenter = await TopScreenPresenter()
            return try await PhoneAuthProvider.provider().verifyPhoneNumber("+973\(digits)", uiDelegate: presenter)
        } catch {
            #if DEBUG
            print("⚠️ Phone code not sent: \(error as NSError)")
            #endif
            throw Self.map(error)
        }
    }

    func verify(code: String, verificationId: String) async throws -> String {
        let credential = PhoneAuthProvider.provider().credential(withVerificationID: verificationId,
                                                                 verificationCode: code)
        do {
            return try await Auth.auth().signIn(with: credential).user.uid
        } catch {
            throw Self.map(error)
        }
    }

    func signIn(phone: String, password: String) async throws -> String {
        do {
            return try await Auth.auth().signIn(withEmail: Self.loginEmail(for: phone), password: password).user.uid
        } catch {
            throw Self.map(error)
        }
    }

    func signIn(email: String, password: String) async throws -> String {
        do {
            return try await Auth.auth().signIn(withEmail: EmailFormat.normalised(email), password: password).user.uid
        } catch {
            let mapped = Self.map(error)
            if case .wrongPassword = mapped { throw AuthError.wrongEmailPassword }
            throw mapped
        }
    }

    func requestLoginEmail(_ email: String) async throws {
        guard EmailFormat.isValid(email) else { throw AuthError.invalidEmail }
        guard let user = Auth.auth().currentUser else { throw AuthError.needsFreshCode }
        guard user.providerData.contains(where: { $0.providerID == EmailAuthProviderID }) else {
            // The password comes first; the email replaces its hidden address.
            throw AuthError.needsFreshCode
        }
        do {
            try await user.sendEmailVerification(beforeUpdatingEmail: EmailFormat.normalised(email))
        } catch {
            throw Self.map(error)
        }
    }

    func verifiedLoginEmail() async -> String? {
        guard let user = Auth.auth().currentUser else { return nil }
        try? await user.reload()
        guard let email = Auth.auth().currentUser?.email, !email.hasSuffix("@phone.benah.app") else { return nil }
        return email
    }

    func setPassword(_ password: String) async throws {
        guard PasswordRules.isValid(password) else { throw AuthError.weakPassword }
        guard let user = Auth.auth().currentUser else { throw AuthError.needsFreshCode }
        do {
            // An account that already has a password (members, and staff who log in with
            // email and have no phone number) just changes it.
            if user.providerData.contains(where: { $0.providerID == EmailAuthProviderID }) {
                try await user.updatePassword(to: password)
            } else {
                // A number that only ever used SMS codes: add the hidden login address.
                guard let phone = currentPhoneNumber else { throw AuthError.needsFreshCode }
                let credential = EmailAuthProvider.credential(withEmail: Self.loginEmail(for: phone),
                                                              password: password)
                _ = try await user.link(with: credential)
            }
        } catch let error as AuthError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func sendPasswordReset(toEmail email: String) async throws {
        guard EmailFormat.isValid(email) else { throw AuthError.invalidEmail }
        do {
            try await Auth.auth().sendPasswordReset(withEmail: EmailFormat.normalised(email))
        } catch {
            throw Self.map(error)
        }
    }

    func signOut() throws {
        try Auth.auth().signOut()
    }

    func deleteCurrentUser() async throws {
        guard let user = Auth.auth().currentUser else { throw AuthError.needsFreshCode }
        do {
            try await user.delete()
        } catch {
            throw Self.map(error)
        }
    }

    /// Turns Firebase's error codes into messages from the Figma screens.
    private static func map(_ error: Error) -> AuthError {
        switch AuthErrorCode(rawValue: (error as NSError).code) {
        case .invalidVerificationCode: .invalidCode
        case .sessionExpired: .expiredCode
        case .tooManyRequests: .tooManyAttempts
        case .invalidPhoneNumber, .missingPhoneNumber: .invalidNumber
        case .wrongPassword, .invalidCredential, .userNotFound: .wrongPassword
        case .invalidEmail, .invalidRecipientEmail: .invalidEmail
        case .emailAlreadyInUse, .credentialAlreadyInUse: .emailInUse
        case .weakPassword: .weakPassword
        case .requiresRecentLogin: .needsFreshCode
        case .quotaExceeded: .smsLimitReached
        case .webContextCancelled: .checkCancelled
        case .captchaCheckFailed, .appNotVerified, .missingAppToken, .notificationNotForwarded,
             .appNotAuthorized, .missingClientIdentifier, .webContextAlreadyPresented: .appCheckFailed
        case .networkError, .webNetworkRequestFailed: .noConnection
        default: .unknown(error.localizedDescription)
        }
    }
}

/// Shows Firebase's reCAPTCHA page on top of the current screen.
///
/// 📘 Learning note: with `uiDelegate: nil` Firebase presents from the window's root
/// screen. If a sheet is already open on it, iOS refuses and the code is never sent.
/// This finds the top-most screen instead.
@MainActor
final class TopScreenPresenter: NSObject, @preconcurrency AuthUIDelegate {
    func present(_ viewControllerToPresent: UIViewController, animated flag: Bool,
                 completion: (() -> Void)? = nil) {
        Self.topScreen()?.present(viewControllerToPresent, animated: flag, completion: completion)
    }

    func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        Self.topScreen()?.dismiss(animated: flag, completion: completion)
    }

    private static func topScreen() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
