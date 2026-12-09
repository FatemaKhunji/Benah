// BiometricService.swift
// Task A4 (Session), owner: Sarah. Face ID / Touch ID to unlock the app.
//
// 📘 Learning note: what Face ID does here
// Logging in (code or password) happens once. After that the app stays logged in, and
// Face ID is a LOCK in front of it, like banking apps: when Benah opens, you look at
// the phone to get in. Apple's LocalAuthentication framework does the face check on the
// phone; the app only gets "yes" or "no", never the face itself. Free, no account needed.
//
// In the Simulator: Features → Face ID → Enrolled, then "Matching Face" or
// "Non-matching Face" while the prompt is showing.
// Info.plist needs NSFaceIDUsageDescription (the sentence iOS shows the first time).

import Foundation
import LocalAuthentication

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
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = "Use password"
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                    localizedReason: reason)
        } catch {
            return false
        }
    }
}
