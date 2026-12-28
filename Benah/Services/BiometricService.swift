// BiometricService.swift
// Task A4 (Session), owner: Sarah. Face ID / Touch ID to unlock the app.
//
// 📘 Learning note: what Face ID does here
// Logging in happens once. After that the app stays logged in and opens straight to
// Home. Face ID is a quicker way to LOG IN after signing out: the log-in screen asks for
// Face ID, then uses the number + password saved on this phone (SavedLogin below). Apple's LocalAuthentication framework does the face check on the
// phone; the app only gets "yes" or "no", never the face itself. Free, no account needed.
//
// In the Simulator: Features → Face ID → Enrolled, then "Matching Face" or
// "Non-matching Face" while the prompt is showing.
// Info.plist needs NSFaceIDUsageDescription (the sentence iOS shows the first time).

import Foundation
import LocalAuthentication
import Security

enum BiometricService {
    enum Kind {
        case faceID, touchID, opticID, none

        var name: String {
            switch self {
            case .faceID: "Face ID"
            case .touchID: "Touch ID"
            case .opticID: "Optic ID"
            case .none: "Face ID"
            }
        }

        /// SF Symbol for the unlock button.
        var symbol: String {
            switch self {
            case .touchID: "touchid"
            case .opticID: "opticid"
            case .faceID, .none: "faceid"
            }
        }
    }

    /// What this device has, if it's set up (enrolled).
    static var available: Kind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .none
        }
    }

    static var isAvailable: Bool { available != .none }

    /// Shows the system Face ID prompt. Returns true when it's the right person.
    /// Cancelling or failing returns false (the screen then offers the password).
    static func authenticate(reason: String, cancelTitle: String = "Use password") async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = cancelTitle
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                    localizedReason: reason)
        } catch {
            return false
        }
    }
    
    /// True when this iPhone has a passcode (or Face ID / Touch ID), so App lock can work.
    static var canLock: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    /// Face ID or Touch ID, and the iPhone's passcode if that doesn't work.
    static func unlock(reason: String) async -> Bool {
        let context = LAContext()
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

/// Face ID log in: after a password log in (or sign-up), the number and password are kept
/// in this phone's Keychain. The log-in screen gives them back only after a Face ID check,
/// so Face ID is asked when logging in, never when opening an app that's already logged in.
/// Kept after Sign out (that's when it's needed); replaced when someone else logs in.
enum SavedLogin {
    private static let service = "benah.savedLogin"

    /// Face ID log in is on for this phone (the "Turn on Face ID" answer).
    static var isFaceIDOn: Bool { UserDefaults.standard.bool(forKey: "faceIDEnabled") }

    /// The saved number (8 digits), if any.
    static var phone: String? { load()?.phone }

    static func save(phone: String, password: String) {
        let digits = PhoneFormat.digits(phone)
        guard !digits.isEmpty, !password.isEmpty else { return }
        clear()
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: digits,
            kSecValueData as String: Data(password.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load() -> (phone: String, password: String)? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let dict = result as? [String: Any],
              let phone = dict[kSecAttrAccount as String] as? String,
              let data = dict[kSecValueData as String] as? Data,
              let password = String(data: data, encoding: .utf8) else { return nil }
        return (phone, password)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Someone else is now signed in on this phone: forget the other person's login.
    static func forgetUnless(phone: String?) {
        guard let saved = self.phone else { return }
        if saved != PhoneFormat.digits(phone ?? "") { clear() }
    }
}
