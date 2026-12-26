// PrivacySecurityView.swift
// Profile → Privacy & security: change password, a link to the iPhone's own settings
// for permissions, and what Benah keeps about you.
//
// 📘 Learning note: opening the iPhone's Settings
// An app can't change its permissions itself. `UIApplication.openSettingsURLString`
// opens Benah's page in the Settings app, where the person turns them on or off.

import SwiftUI

struct PrivacySecurityView: View {
    @AppStorage("appLockEnabled") private var appLockEnabled = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                lockSection
                signInSection
                keepsSection
            }
            .padding(Space.s20)
            .padding(.bottom, 80) // room for the floating tab bar
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Privacy & security")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Privacy & security")
    }

    // MARK: Sections
    
    private var lockSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("App lock")
            card {
                Toggle(isOn: Binding(get: { appLockEnabled },
                                     set: { on in Task { await setLock(on) } })) {
                    HStack(spacing: Space.s12) {
                        Image(systemName: "lock")
                            .font(.body)
                            .foregroundStyle(Color.benah.brandNavy)
                            .frame(width: 32, height: 32)
                            .background(Color.benah.brandNavyTint,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("App lock")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("Ask for \(unlockName) to open Benah")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
                .tint(Color.benah.brandNavy)
                .padding(.vertical, Space.s12)
                .disabled(!BiometricService.canLock)
            }
            Text(BiometricService.canLock
                 ? "When it's on, Benah asks every time you open it or come back to it."
                 : "Set a passcode on your iPhone to use App lock.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }

    private var unlockName: String {
        BiometricService.isAvailable ? "\(BiometricService.available.name) or your passcode" : "your passcode"
    }

    /// Turning it on or off asks for Face ID / passcode first, so only the owner can change it.
    private func setLock(_ on: Bool) async {
        let ok = await BiometricService.unlock(reason: on ? "Turn on App lock." : "Turn off App lock.")
        if ok { appLockEnabled = on }
    }

    private var signInSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Sign in")
            card {
                NavigationLink { ChangePasswordView() } label: {
                    row(icon: "key", title: "Change password", subtitle: "Choose a new password")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var keepsSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("What Benah keeps")
            card {
                Text("Your name, mobile number and email (if you added one), your groups and your payment records. Calendar access is add-only: Benah adds events and never reads yours.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Space.s12)
            }
        }
    }

    // MARK: Pieces

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .benahFont(.labelM)
            .foregroundStyle(Color.benah.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, Space.s16)
            .background(Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private func row(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: Space.s12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(Color.benah.brandNavy)
                .frame(width: 32, height: 32)
                .background(Color.benah.brandNavyTint,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(subtitle)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(Color.benah.textTertiary)
        }
        .padding(.vertical, Space.s12)
        .contentShape(Rectangle())
    }
}
