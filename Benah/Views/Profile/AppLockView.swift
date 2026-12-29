// AppLockView.swift
// The lock screen shown over the whole app when App lock is on. With a Benah PIN it asks
// for Face ID first and then the PIN, and never the iPhone passcode. Without a PIN it
// asks for Face ID, Touch ID or the iPhone passcode by itself.
//
// 📘 Learning note: scenePhase
// `scenePhase` says if the app is active, inactive or in the background. We lock when
// the app goes to the background, and ask again as soon as it is active again.

import SwiftUI

struct AppLockView: View {
    let name: String
    let userId: String
    let onUnlocked: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var isChecking = false
    @State private var failed = false
    @State private var pinMessage: String?
    @State private var showPad = false
    @State private var counting = false

    /// Navy in light mode and the dark navy the app already uses in dark mode: `brandNavy` turns bright blue in
    /// dark mode, which is wrong behind a white logo and white text.
    private static let navy = Color(lightHex: 0x263D60, darkHex: 0x18314B)

    private var hasPIN: Bool { BenahPIN.hasPIN(for: userId) }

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
            Self.navy.ignoresSafeArea()
            VStack(spacing: Space.s16) {
                Image("LaunchLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .padding(Space.s16)
                    .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .accessibilityHidden(true)
                Text(name.isEmpty ? "Welcome back" : "Welcome back, \(name)")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textOnBrand)
                if hasPIN {
                    pinSection
                } else {
                    passcodeSection
                }
            }
            .padding(Space.s20)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { failed = false; pinMessage = nil; showPad = false }
            // Ask by itself, but not again right after a failed try (the person taps Unlock).
            if phase == .active, !failed, !hasPIN || BiometricService.isAvailable { Task { await unlock() } }
        }
    }

    // MARK: With a Benah PIN

    private var pinSection: some View {
        VStack(spacing: Space.s20) {
            if showPad || !BiometricService.isAvailable {
                PINPadView(length: BenahPIN.length(for: userId), title: "Enter your PIN",
                           message: pinMessage, isError: pinMessage != nil, onNavy: true) { checkPIN($0) }
                if BiometricService.isAvailable {
                    Button("Use \(BiometricService.available.name)") {
                        showPad = false
                        Task { await unlock() }
                    }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textOnBrand)
                }
            } else {
                Text(status)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textOnBrand.opacity(0.8))
                Button("Use PIN") { showPad = true }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textOnBrand)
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
                .foregroundStyle(Color.benah.textOnBrand.opacity(0.8))
            if failed {
                Button("Unlock") { Task { await unlock() } }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Self.navy)
                    .padding(.horizontal, Space.s24)
                    .padding(.vertical, Space.s12)
                    .background(.white, in: Capsule())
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
