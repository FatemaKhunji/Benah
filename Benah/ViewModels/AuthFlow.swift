// AuthFlow.swift
// Tasks A2–A4 (Register, Log in, Phone OTP, Session), owner: Sarah.
//
// Team decisions:
//   • The mobile number is required; email is optional contact info.
//   • SMS codes are different every time (real app). A PASSWORD is the backup in case
//     SMS doesn't arrive, and FACE ID unlocks the app after that.
//
//   Logged in:      Splash → (Face ID unlock) → Home
//   Not logged in:  Splash → Onboarding (the logo waves hello, then the feature cards)
//   ├─ Create account → Mobile number → Code
//   │                → Nice to meet you (name, email?, password) → Turn on Face ID? → Home
//   └─ I already have an account → Number + password → Home
//                                  ├─ Log in with a code → Mobile number → Code → Home
//                                  └─ Forgot password? → Mobile number → Code → New password → Home
//
// 📘 Learning note: why "routes"?
// The account screens live in one NavigationStack (Views/Auth/AuthFlowView.swift).
// A screen says *where to go next* by returning an `AuthRoute`; the stack pushes it.
// Screens never create each other directly, so each one can be previewed on its own.

import Foundation

/// Why a code is being sent; decides where the code screen goes next.
enum CodePurpose: Hashable {
    case createAccount
    case logIn
    case resetPassword
}

enum AuthRoute: Hashable {
    /// "What's your mobile number?" for a code (create account, log in by code, reset).
    case phone(CodePurpose, prefill: String?)
    /// Mobile number + password (the number pre-filled when we already know it).
    case logIn(prefill: String?)
    case code(VerificationRequest)
    /// Code was right but this number has no account yet: name, email, password.
    case name(userId: String, phone: String)
    /// Forgot password: code was right, choose a new password.
    case newPassword(userId: String)
    /// Logged in with a password that doesn't meet the rules (e.g. one chosen on Firebase's
    /// reset page, which accepts 6 characters): choose a stronger one before going in.
    case strongerPassword(userId: String)
}

/// Everything the code screen needs.
struct VerificationRequest: Hashable {
    /// 8-digit Bahrain number without +973.
    var phone: String
    /// From AuthService.sendCode; replaced when a new code is sent.
    var verificationId: String
    var purpose: CodePurpose
}

enum PhoneFormat {
    /// Keeps only digits and drops a leading 973 country code if pasted in.
    static func digits(_ text: String) -> String {
        var digits = text.filter(\.isNumber)
        if digits.count == 11, digits.hasPrefix("973") { digits.removeFirst(3) }
        return digits
    }

    /// Bahrain mobile numbers have 8 digits and start with 3 or 6.
    static func isValidBahrainMobile(_ text: String) -> Bool {
        let d = digits(text)
        return d.count == 8 && (d.hasPrefix("3") || d.hasPrefix("6"))
    }

    /// As the user types: "391234" → "3912 34" (at most 8 digits).
    static func typing(_ text: String) -> String {
        let d = String(digits(text).prefix(8))
        guard d.count > 4 else { return d }
        return "\(d.prefix(4)) \(d.dropFirst(4))"
    }

    /// "3XXXXXXX" → "+973 3XXX XXXX"
    static func display(_ number: String) -> String {
        "+973 \(typing(number))"
    }

    static let invalidMessage = "Enter an 8-digit Bahrain mobile number, e.g. 3XXX XXXX"
}

/// Checks the shape of an email address: something@something.something
enum EmailFormat {
    static func isValid(_ email: String) -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespaces)
        return trimmed.wholeMatch(of: #/[^@\s]+@[^@\s]+\.[^@\s]{2,}/#) != nil
    }

    /// Trimmed and lower-case, the way Firebase and the login lookup store it.
    static func normalised(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

