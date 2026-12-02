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
// 💸 Codes: Firebase creates a new random code for every real number, but sending real
// SMS needs the paid Blaze plan (billed per SMS). Firebase *test* numbers (console →
// Authentication → Phone → Phone numbers for testing) never send an SMS and use the
// code you chose there. The sample backend (no Firebase) makes a new random code each
// time and shows it on the code screen as a pretend SMS.
//
// Firebase console: turn on BOTH sign-in methods, Phone and Email/Password.

import Foundation
import FirebaseAuth

protocol AuthService: AnyObject, Sendable {
    /// The signed-in user's id, or nil.
    var currentUserId: String? { get }
    /// The signed-in user's mobile number, 8 digits without +973 (nil if signed out).
    var currentPhoneNumber: String? { get }

    /// Code step 1: send a code to a Bahrain number like "39123456". Returns the verification id.
    func sendCode(toLocalNumber number: String) async throws -> String
    /// Code step 2: check the code. Signs in and returns the user id.
    func verify(code: String, verificationId: String) async throws -> String

    /// Logs in with mobile number + password. Returns the user id.
    func signIn(phone: String, password: String) async throws -> String
    /// Creates or changes the password of the signed-in user (after a code check).
    func setPassword(_ password: String) async throws

    func signOut() throws
}

enum AuthError: LocalizedError {
    case invalidCode, expiredCode, tooManyAttempts, invalidNumber
    case wrongPassword, weakPassword, needsFreshCode
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .invalidCode: "That code isn't right. Check it and try again."
        case .expiredCode: "This code has expired. Ask for a new one."
        case .tooManyAttempts: "Too many attempts. Try again later."
        case .invalidNumber: "Enter a valid Bahrain mobile number."
        case .wrongPassword: "That number and password don't match. Try again, or log in with a code."
        case .weakPassword: "Choose a stronger password: at least 8 characters, with letters and numbers."
        case .needsFreshCode: "For your security, verify your number with a new code first."
        case .unknown(let message): message
        }
    }
}

/// Password rules shown on the Create password and New password screens.
enum PasswordRules {
    static let minimumLength = 8

    static func hasLength(_ p: String) -> Bool { p.count >= minimumLength }
    static func hasLetter(_ p: String) -> Bool { p.contains(where: \.isLetter) }
    static func hasNumber(_ p: String) -> Bool { p.contains(where: \.isNumber) }
    static func isValid(_ p: String) -> Bool { hasLength(p) && hasLetter(p) && hasNumber(p) }
}

// MARK: - Firebase

final class FirebaseAuthService: AuthService, @unchecked Sendable {
    init() {
        #if DEBUG
        // Lets Firebase *test* numbers sign in without an Apple push or reCAPTCHA check.
        // Only works with the fictional numbers you list in the Firebase console.
        Auth.auth().settings?.isAppVerificationDisabledForTesting = true
        #endif
    }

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
            return try await PhoneAuthProvider.provider().verifyPhoneNumber("+973\(digits)", uiDelegate: nil)
        } catch {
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

    func setPassword(_ password: String) async throws {
        guard PasswordRules.isValid(password) else { throw AuthError.weakPassword }
        guard let user = Auth.auth().currentUser, let phone = currentPhoneNumber else {
            throw AuthError.needsFreshCode
        }
        do {
            let hasPassword = user.providerData.contains { $0.providerID == EmailAuthProviderID }
            if hasPassword {
                try await user.updatePassword(to: password)
            } else {
                let credential = EmailAuthProvider.credential(withEmail: Self.loginEmail(for: phone),
                                                              password: password)
                _ = try await user.link(with: credential)
            }
        } catch {
            throw Self.map(error)
        }
    }

    func signOut() throws {
        try Auth.auth().signOut()
    }

    /// Turns Firebase's error codes into messages from the Figma screens.
    private static func map(_ error: Error) -> AuthError {
        switch AuthErrorCode(rawValue: (error as NSError).code) {
        case .invalidVerificationCode: .invalidCode
        case .sessionExpired: .expiredCode
        case .tooManyRequests: .tooManyAttempts
        case .invalidPhoneNumber, .missingPhoneNumber: .invalidNumber
        case .wrongPassword, .invalidCredential, .userNotFound, .invalidEmail: .wrongPassword
        case .weakPassword: .weakPassword
        case .requiresRecentLogin: .needsFreshCode
        default: .unknown(error.localizedDescription)
        }
    }
}

// MARK: - Sample (no Firebase)

/// Works without Firebase. Saves the login, passwords and codes on this phone only.
final class SampleAuthService: AuthService, @unchecked Sendable {
    private(set) var currentUserId: String?
    private(set) var currentPhoneNumber: String?
    /// The last code "sent" by SMS. The code screen shows it as a pretend SMS.
    private(set) var lastSentCode: String?

    /// Test password for the sample accounts (Fatima, Khalid).
    static let testPassword = "Benah2026"

    private var codes: [String: String] = [:]              // verification id → code
    private var passwords: [String: String]                // phone → password
    private let remembersSession: Bool
    private static let userKey = "sample.signedInUserId"
    private static let phoneKey = "sample.signedInPhone"
    private static let passwordsKey = "sample.passwords"

    /// - Parameters:
    ///   - userId: start signed in as this user (previews). nil = use the saved session,
    ///     or start signed out the very first time.
    ///   - remembersSession: false for previews, so nothing is saved.
    init(signedInAs userId: String? = nil, remembersSession: Bool = true) {
        self.remembersSession = remembersSession
        let saved = remembersSession
            ? (UserDefaults.standard.dictionary(forKey: Self.passwordsKey) as? [String: String]) ?? [:]
            : [:]
        var seeded = saved
        for user in SampleData.allUsers where seeded[user.phone] == nil {
            seeded[user.phone] = Self.testPassword
        }
        passwords = seeded

        if let userId {
            currentUserId = userId
            currentPhoneNumber = SampleData.allUsers.first { $0.id == userId }?.phone
        } else if remembersSession {
            currentUserId = UserDefaults.standard.string(forKey: Self.userKey)
            currentPhoneNumber = UserDefaults.standard.string(forKey: Self.phoneKey)
        }
    }

    func sendCode(toLocalNumber number: String) async throws -> String {
        let digits = number.filter(\.isNumber)
        guard digits.count == 8 else { throw AuthError.invalidNumber }
        let code = String(format: "%06d", Int.random(in: 0...999_999))
        let verificationId = UUID().uuidString
        codes[verificationId] = code
        lastSentCode = code
        // Remember which number this ticket is for.
        codes[verificationId + ".phone"] = digits
        return verificationId
    }

    func verify(code: String, verificationId: String) async throws -> String {
        guard let expected = codes[verificationId], let phone = codes[verificationId + ".phone"] else {
            throw AuthError.expiredCode
        }
        guard code == expected else { throw AuthError.invalidCode }
        codes[verificationId] = nil
        signIn(asPhone: phone)
        return currentUserId ?? ""
    }

    func signIn(phone: String, password: String) async throws -> String {
        let digits = PhoneFormat.digits(phone)
        guard let saved = passwords[digits], saved == password else { throw AuthError.wrongPassword }
        signIn(asPhone: digits)
        return currentUserId ?? ""
    }

    func setPassword(_ password: String) async throws {
        guard PasswordRules.isValid(password) else { throw AuthError.weakPassword }
        guard let phone = currentPhoneNumber else { throw AuthError.needsFreshCode }
        passwords[phone] = password
        if remembersSession {
            UserDefaults.standard.set(passwords, forKey: Self.passwordsKey)
        }
    }

    func signOut() throws {
        currentUserId = nil
        currentPhoneNumber = nil
        saveSession()
    }

    private func signIn(asPhone phone: String) {
        let existing = SampleData.allUsers.first { $0.phone == phone }
        currentUserId = existing?.id ?? "u_\(phone)"
        currentPhoneNumber = phone
        saveSession()
    }

    private func saveSession() {
        guard remembersSession else { return }
        UserDefaults.standard.set(currentUserId, forKey: Self.userKey)
        UserDefaults.standard.set(currentPhoneNumber, forKey: Self.phoneKey)
    }
}
