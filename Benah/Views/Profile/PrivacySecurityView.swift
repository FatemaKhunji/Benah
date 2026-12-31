// PrivacySecurityView.swift
// Profile → Privacy & security: App lock with a Benah PIN, change password, a link to the
// iPhone's own settings for permissions, and what Benah keeps about you.
//
// 📘 Learning note: opening the iPhone's Settings
// An app can't change its permissions itself. `UIApplication.openSettingsURLString`
// opens Benah's page in the Settings app, where the person turns them on or off.

import SwiftUI

struct PrivacySecurityView: View {
    @Environment(AppSession.self) private var session
    /// Staff accounts turn this off: only member accounts can be deleted from the app.
    var showsDelete = true
    @State private var hasPIN = false
    @State private var askPINToTurnOn = false
    @State private var askPINToTurnOff = false
    @State private var showSetPIN = false

    private var uid: String { session.userId ?? "" }
    
    private var appLockEnabled: Bool { session.appLockOn }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                lockSection
                signInSection
                keepsSection
                if showsDelete { deleteSection }
            }
            .padding(Space.s20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Privacy & security")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Privacy & security")
        .onAppear { hasPIN = BenahPIN.hasPIN(for: uid) }
        .navigationDestination(isPresented: $showSetPIN) { SetPINView(turnsOnLock: true) }
        .navigationDestination(isPresented: $askPINToTurnOn) {
            ConfirmPINSheet(title: "Enter your PIN to turn on App lock", note: nil, forgotChoosesNewPIN: true) {
                Task { await session.setAppLock(true) }
            }
        }
        .navigationDestination(isPresented: $askPINToTurnOff) {
            ConfirmPINSheet(title: "Enter your PIN to turn off App lock", note: "Your Benah PIN is removed too.") {
                Task {
                    await session.setAppLock(false)
                    BenahPIN.remove(for: uid)
                    hasPIN = false
                }
            }
        }
    }

    // MARK: Sections

    /// One card for the lock and its PIN: turning it on sets the PIN, turning it off removes it.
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
                            Text("Open Benah with \(unlockName)")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
                .tint(Color.benah.brandNavy)
                .padding(.vertical, Space.s12)
                if appLockEnabled && hasPIN {
                    Divider()
                    NavigationLink { SetPINView() } label: {
                        row(icon: "number.circle", title: "Change PIN",
                            subtitle: "\(BenahPIN.length(for: uid)) digits")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var unlockName: String {
        BiometricService.isAvailable ? "\(BiometricService.available.name) or your Benah PIN" : "your Benah PIN"
    }

    /// Turning it on opens the PIN screen, and the lock turns on when the PIN is saved.
    /// Turning it off asks for the PIN and removes it. If this phone still has a PIN while the
    /// lock is off (turned off on another phone), that PIN turns it on again.
    private func setLock(_ on: Bool) async {
        if hasPIN {
            if on { askPINToTurnOn = true } else { askPINToTurnOff = true }
        } else if on {
            showSetPIN = true
        } else if await BiometricService.unlock(reason: "Turn off App lock.") {
            await session.setAppLock(false)
        }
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
            Text("Your name, mobile number and email (if you added one), your groups and your payment records. Calendar access is add-only: Benah adds events and never reads yours.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var deleteSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Account")
            card {
                NavigationLink { DeleteAccountView() } label: {
                    row(icon: "trash", title: "Delete account", subtitle: "Remove your login and your profile",
                        isDestructive: true)
                }
                .buttonStyle(.plain)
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

    /// `isDestructive` shows the icon and title in red, for something that can't be undone.
    private func row(icon: String, title: String, subtitle: String, isDestructive: Bool = false) -> some View {
        HStack(spacing: Space.s12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(isDestructive ? Color.benah.danger : Color.benah.brandNavy)
                .frame(width: 32, height: 32)
                .background(isDestructive ? Color.benah.dangerTint : Color.benah.brandNavyTint,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(isDestructive ? Color.benah.danger : Color.benah.textPrimary)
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

extension AppSession {
    /// App lock is saved with the account. The PIN stays on this phone.
    /// Only counted when the loaded profile is the signed-in account's (right after a
    /// sign-in the previous account's profile can still be in memory for a moment).
    var appLockOn: Bool {
        currentUser?.id == userId && currentUser?.appLockEnabled == true
    }

    func setAppLock(_ on: Bool) async {
        guard var user = currentUser, user.id == userId else { return }
        user.appLockEnabled = on
        try? await saveProfile(user)
        // A copy for this phone, so the app can lock as soon as it opens.
        UserDefaults.standard.set(on, forKey: "appLockEnabled")
    }
}
