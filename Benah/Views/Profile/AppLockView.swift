// AppLockView.swift
// The lock screen shown over the whole app when App lock is on. With a Benah PIN it asks
// for Face ID first and then the PIN, and never the iPhone passcode. Without a PIN it
// asks for Face ID, Touch ID or the iPhone passcode by itself. "Forgot PIN?" asks for the
// account's password; then the old PIN is removed and RootView asks for a new one.
//
// 📘 Learning note: scenePhase
// `scenePhase` says if the app is active, inactive or in the background. We lock when
// the app goes to the background, and ask again as soon as it is active again.

import SwiftUI

struct AppLockView: View {
    let name: String
    let userId: String
    let onUnlocked: () -> Void
    /// Forgot PIN: the password was right and the old PIN is gone.
    let onPINRemoved: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var isChecking = false
    @State private var failed = false
    @State private var pinMessage: String?
    @State private var showPad = false
    @State private var forgotPIN = false
    @State private var counting = false

    /// Never for an admin: they have no Benah PIN, also if one was made before (31 Dec).
    private var hasPIN: Bool { !session.isAdmin && BenahPIN.hasPIN(for: userId) }

    private var status: String {
        if failed { return "Couldn't unlock. Try again." }
        switch BiometricService.available {
        case .faceID: return "Looking for your face…"
        case .touchID: return "Touch the sensor to unlock"
        case .opticID: return "Looking for your eyes…"
        case .none: return "Enter your passcode to unlock"
        }
    }

    var body: some View {
        ZStack {
            // The app's own navy tint: light blue-grey in light mode, the dark navy in dark mode.
            Color.benah.brandNavyTint.ignoresSafeArea()
            VStack(spacing: Space.s16) {
                Image("BenahLaunchLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .padding(Space.s16)
                    .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
                    .accessibilityHidden(true)
                Text(name.isEmpty ? "Welcome back" : "Welcome back, \(name)")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                if hasPIN {
                    pinSection
                } else {
                    passcodeSection
                }
            }
            .padding(Space.s20)
            .opacity(forgotPIN ? 0 : 1)
            .accessibilityHidden(forgotPIN)
            if forgotPIN {
                ForgotPINView(onBack: { forgotPIN = false; showPad = true }) {
                    BenahPIN.remove(for: userId)
                    onPINRemoved()
                }
                .benahScreenBackground()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { failed = false; pinMessage = nil; showPad = false }
            // Ask by itself, but not again right after a failed try (the person taps Unlock).
            // Nor while they type their password after "Forgot PIN?".
            if phase == .active, !failed, !forgotPIN, !hasPIN || BiometricService.isAvailable { Task { await unlock() } }
        }
    }

    // MARK: With a Benah PIN

    private var pinSection: some View {
        VStack(spacing: Space.s20) {
            if showPad || !BiometricService.isAvailable {
                PINPadView(length: BenahPIN.length(for: userId), title: "Enter your PIN",
                           message: pinMessage, isError: pinMessage != nil) { checkPIN($0) }
                HStack(spacing: Space.s24) {
                    Button("Forgot PIN?") { forgotPIN = true }
                    if BiometricService.isAvailable {
                        Button("Use \(BiometricService.available.name)") {
                            showPad = false
                            Task { await unlock() }
                        }
                    }
                }
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            } else {
                Text(status)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textPrimary.opacity(0.8))
                Button("Use PIN") { showPad = true }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
            }
        }
    }

    private func checkPIN(_ pin: String) {
        if BenahPIN.check(pin, for: userId) {
            onUnlocked()
            return
        }
        if BenahPIN.pausedMessage(for: userId) != nil {
            countDown()
        } else {
            let left = BenahPIN.triesLeft(for: userId)
            pinMessage = "Wrong PIN. \(left) \(left == 1 ? "try" : "tries") left."
        }
    }

    /// Shows the time left while the PIN is paused, and clears the message when it ends.
    private func countDown() {
        guard !counting else { return }
        counting = true
        Task {
            while let message = BenahPIN.pausedMessage(for: userId) {
                pinMessage = message
                try? await Task.sleep(for: .seconds(1))
            }
            pinMessage = nil
            counting = false
        }
    }

    // MARK: Without a PIN (the iPhone passcode)

    private var passcodeSection: some View {
        VStack(spacing: Space.s16) {
            Text(status)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textPrimary.opacity(0.8))
            if failed {
                Button("Unlock") { Task { await unlock() } }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textOnBrand)
                    .padding(.horizontal, Space.s24)
                    .padding(.vertical, Space.s12)
                    .background(Color.benah.brandNavy, in: Capsule())
            }
        }
    }

    private func unlock() async {
        guard !isChecking else { return }
        isChecking = true
        failed = false
        let ok = hasPIN
            ? await BiometricService.authenticate(reason: "Unlock Benah.", cancelTitle: "Use PIN")
            : await BiometricService.unlock(reason: "Unlock Benah.")
        isChecking = false
        if ok { onUnlocked() } else { failed = true; showPad = true }
    }
}
