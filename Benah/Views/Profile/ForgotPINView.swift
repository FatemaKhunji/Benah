// ForgotPINView.swift
// "Forgot PIN?": the person types their Benah password instead of the PIN. Shown inside the
// lock screen, the PIN check for App lock, and Change PIN; each decides what happens next.
// Forgot the password too? They sign out, and get back in with "Forgot your password?".
//
// 📘 Learning note: why the password
// The PIN can't be read back or sent to anyone (see BenahPIN.swift), so it can only be
// replaced. The password proves it is the account's owner, so someone holding the phone
// can't use "Forgot PIN?" to get around the lock.

import SwiftUI

struct ForgotPINView: View {
    /// Back to the PIN keypad.
    let onBack: () -> Void
    /// The password was right.
    let onVerified: () -> Void

    @Environment(AppSession.self) private var session
    @State private var password = ""
    @State private var problem: String?
    @State private var busy = false
    /// Saved, so closing this screen or the app doesn't give new tries.
    @AppStorage("forgotPINWrongTries") private var wrongTries = 0
    @State private var confirmSignOut = false

    private static let maxTries = 5
    private static let pauseKey = "forgotPINPausedUntil"

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s20) {
                VStack(spacing: Space.s8) {
                    Text("Forgot your PIN?")
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Enter your Benah password to continue without it.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                }
                PasswordField(label: "Password", text: $password, error: problem,
                              placeholder: "Enter your password")
                    .submitLabel(.continue)
                    .onSubmit { Task { await submit() } }
                Button(busy ? "Checking…" : "Continue") { Task { await submit() } }
                    .buttonStyle(.benah(.primary))
                    .disabled(password.isEmpty || busy)
                Button("Use PIN instead") { onBack() }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .disabled(busy)
                Button("Forgot your password too?") { confirmSignOut = true }
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .disabled(busy)
            }
            .padding(Space.s20)
            .padding(.top, Space.s24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .alert("Sign out to reset your password?", isPresented: $confirmSignOut) {
            Button("Sign out", role: .destructive) { Task { await signOut() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("On the log in screen, tap \"Forgot your password?\". Once you're back in, you'll choose a new PIN.")
        }
    }

    private func submit() async {
        guard !password.isEmpty, !busy, let user = session.currentUser else { return }
        if let paused = pausedMessage() { problem = paused; return }
        busy = true
        defer { busy = false }
        problem = nil
        let typed = password
        do {
            // Staff log in with their email, members with their number.
            let uid: String
            if session.isAdmin, let email = user.email {
                uid = try await session.logIn(email: email, password: typed)
            } else {
                uid = try await session.logIn(phone: user.phone, password: typed)
            }
            password = ""
            // Never open one account with another one's password.
            guard uid == user.id else { await session.signOut(); return }
            wrongTries = 0
            onVerified()
        } catch AuthError.wrongPassword, AuthError.wrongEmailPassword {
            password = ""
            wrongPassword()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// 5 wrong passwords pause this for a minute, like the other password checks.
    private func wrongPassword() {
        wrongTries += 1
        if wrongTries >= Self.maxTries {
            wrongTries = 0
            UserDefaults.standard.set(Date.now.addingTimeInterval(60), forKey: Self.pauseKey)
            problem = pausedMessage()
        } else {
            let left = Self.maxTries - wrongTries
            problem = "That password isn't right. \(left) \(left == 1 ? "try" : "tries") left."
        }
    }

    private func pausedMessage() -> String? {
        guard let until = UserDefaults.standard.object(forKey: Self.pauseKey) as? Date, until > .now else { return nil }
        return "Too many tries. Try again in \(Int(until.timeIntervalSinceNow.rounded(.up))) seconds."
    }

    /// The PIN is removed only once the account is really signed out, so getting back in
    /// always needs the full log in.
    private func signOut() async {
        guard let uid = session.userId else { return }
        await session.signOut()
        if session.userId == nil { BenahPIN.remove(for: uid) }
    }
}
