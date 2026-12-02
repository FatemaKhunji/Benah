// VerificationCodeViewModel.swift
// Tasks A2/A3 (Register, Phone OTP log in), owner: Sarah.
// Figma: OTP-EnterCode, OTP-InvalidCode, OTP-TooManyAttempts, OTP-ExpiredCode,
//        EnterAll6DigitsToVerify, OTP-NewCodeSent, OTP-DidntGetACode.
// The code is checked automatically as soon as the 6th digit is typed (or auto-filled
// from Messages). What happens next depends on why the code was sent:
//   create account / log in → existing account: Home;  new number: "Nice to meet you"
//   reset password          → existing account: "New password"; new number: "Nice to meet you"
// (Figma's separate "You're verified" screen is skipped.)
//
// Rules (from the Figma states):
//   • 3 tries per code. A wrong code → "You have 2 attempts left."
//   • After 3 wrong codes → "Too many wrong attempts. Request a new code."
//   • A code is valid for 3 minutes → "This code has expired".
//   • A new code can be requested after 60 seconds.
// Firebase also enforces its own limits; its errors map to the same states.
//
// Codes are different every time. With sample data (no Firebase) the screen shows the
// code as a pretend SMS so you can test without a phone (`testSMSCode`).
// "Send via WhatsApp" from Figma is left out: Firebase can't send WhatsApp codes for free.

import Foundation
import Observation

@Observable
@MainActor
final class VerificationCodeViewModel {
    enum Status: Equatable {
        case entering
        case incomplete                 // tapped Verify with fewer than 6 digits
        case wrongCode(attemptsLeft: Int)
        case tooManyAttempts
        case expired
        case failed(String)             // anything else (e.g. no internet)
    }

    /// Only digits, at most 6. Typing clears a "wrong code" / "incomplete" message.
    var code = "" {
        didSet {
            let cleaned = String(code.filter(\.isNumber).prefix(Self.length))
            if cleaned != code { code = cleaned }
            if oldValue != code, status == .incomplete || status.isFailure { status = .entering }
        }
    }

    /// True when the 6th digit has just been typed and the code can be checked by itself.
    var isReadyToAutoVerify: Bool {
        code.count == Self.length && status == .entering && !isWorking
    }
    private(set) var status: Status = .entering
    private(set) var isWorking = false
    private(set) var secondsUntilResend = VerificationCodeViewModel.resendDelay

    private(set) var request: VerificationRequest
    private var attemptsLeft = VerificationCodeViewModel.maxAttempts
    private var codeSentAt = Date.now
    private let session: AppSession

    static let length = 6
    static let maxAttempts = 3
    static let resendDelay = 60                 // seconds
    static let codeLifetime: TimeInterval = 180 // 3 minutes

    init(request: VerificationRequest, session: AppSession) {
        self.request = request
        self.session = session
    }

    // MARK: - What the screen shows

    var subtitle: String {
        "We sent a 6-digit code by SMS to \(PhoneFormat.display(request.phone))."
    }

    var phoneText: String { PhoneFormat.display(request.phone) }

    /// Sample data only: the code that was "texted", shown as a pretend SMS.
    var testSMSCode: String? {
        (session.auth as? SampleAuthService)?.lastSentCode
    }

    /// Red message under the boxes, or nil.
    var errorMessage: String? {
        switch status {
        case .incomplete: "Enter all 6 digits to verify."
        case .wrongCode(let left):
            "That code doesn't match. You have \(left) \(left == 1 ? "attempt" : "attempts") left."
        case .tooManyAttempts: "Too many wrong attempts. Request a new code."
        case .failed(let message): message
        case .entering, .expired: nil
        }
    }

    /// Red boxes for a wrong or expired code.
    var showsErrorBoxes: Bool {
        switch status {
        case .wrongCode, .tooManyAttempts, .expired: true
        default: false
        }
    }

    /// Faded boxes and no typing once the code can't be used any more.
    var isLocked: Bool { status == .tooManyAttempts || status == .expired }

    var primaryButtonTitle: String {
        switch status {
        case .wrongCode: "Clear and try again"
        case .tooManyAttempts: "Request a new code"
        case .expired: "Send a new code"
        default: "Verify"
        }
    }

    var canResend: Bool { secondsUntilResend == 0 && !isWorking }

    /// "Resend code in 0:42" / "Code expired"
    var countdownText: String {
        if status == .expired { return "Code expired" }
        return "Resend code in \(secondsUntilResend / 60):\(String(format: "%02ld", secondsUntilResend % 60))"
    }

    // MARK: - Timer

    /// Ticks every second while the screen is open (the view's `.task`):
    /// counts down to "Resend code" and notices when the code expires.
    func runClock() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            if secondsUntilResend > 0 { secondsUntilResend -= 1 }
            if status != .expired, Date.now.timeIntervalSince(codeSentAt) >= Self.codeLifetime {
                status = .expired
            }
        }
    }

    // MARK: - Actions

    /// The big bottom button. Returns the next screen when the code is right.
    func primaryButtonTapped() async -> (route: AuthRoute?, toast: String?) {
        switch status {
        case .wrongCode:
            code = ""
            status = .entering
            return (nil, nil)
        case .tooManyAttempts, .expired:
            return (nil, await resend())
        default:
            return (await verify(), nil)
        }
    }

    /// Sends a new code. Returns the toast text ("New code sent"), or nil if it failed.
    func resend() async -> String? {
        isWorking = true
        defer { isWorking = false }
        do {
            request.verificationId = try await session.auth.sendCode(toLocalNumber: request.phone)
            code = ""
            status = .entering
            attemptsLeft = Self.maxAttempts
            codeSentAt = .now
            secondsUntilResend = Self.resendDelay
            return "New code sent to \(phoneText)"
        } catch {
            status = .failed(error.localizedDescription)
            return nil
        }
    }

    private func verify() async -> AuthRoute? {
        guard code.count == Self.length else {
            status = .incomplete
            return nil
        }
        guard Date.now.timeIntervalSince(codeSentAt) < Self.codeLifetime else {
            status = .expired
            return nil
        }

        isWorking = true
        defer { isWorking = false }
        do {
            let userId = try await session.auth.verify(code: code, verificationId: request.verificationId)
            let hasAccount = (try? await session.store.get(AppUser.self, at: FirestorePath.user(userId))) != nil
            guard hasAccount else {
                // New number → "Nice to meet you" (name, optional email, password).
                return .name(userId: userId, phone: request.phone)
            }
            if request.purpose == .resetPassword {
                return .newPassword(userId: userId)
            }
            // Existing account → log in (RootView then shows Home).
            session.analytics.log(.login, ["method": "sms"])
            await session.didSignIn(uid: userId)
            return nil
        } catch AuthError.invalidCode {
            attemptsLeft -= 1
            status = attemptsLeft > 0 ? .wrongCode(attemptsLeft: attemptsLeft) : .tooManyAttempts
        } catch AuthError.expiredCode {
            status = .expired
        } catch AuthError.tooManyAttempts {
            status = .tooManyAttempts
        } catch {
            status = .failed(error.localizedDescription)
        }
        return nil
    }
}

private extension VerificationCodeViewModel.Status {
    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}
