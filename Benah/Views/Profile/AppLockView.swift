// AppLockView.swift
// The lock screen shown over the whole app when App lock is on. It asks for Face ID,
// Touch ID or the passcode by itself, so there is nothing to tap.
//
// 📘 Learning note: scenePhase
// `scenePhase` says if the app is active, inactive or in the background. We lock when
// the app goes to the background, and ask again as soon as it is active again.

import SwiftUI

struct AppLockView: View {
    let name: String
    let onUnlocked: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var isChecking = false
    @State private var failed = false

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
            Color.benah.brandNavy.ignoresSafeArea()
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
                Text(status)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textOnBrand.opacity(0.8))
                if failed {
                    Button("Unlock") { Task { await unlock() } }
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.brandNavy)
                        .padding(.horizontal, Space.s24)
                        .padding(.vertical, Space.s12)
                        .background(.white, in: Capsule())
                }
            }
            .padding(Space.s20)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { failed = false }
            // Ask by itself, but not again right after a failed try (the person taps Unlock).
            if phase == .active, !failed { Task { await unlock() } }
        }
    }

    private func unlock() async {
        guard !isChecking else { return }
        isChecking = true
        failed = false
        let ok = await BiometricService.unlock(reason: "Unlock Benah.")
        isChecking = false
        if ok { onUnlocked() } else { failed = true }
    }
}
