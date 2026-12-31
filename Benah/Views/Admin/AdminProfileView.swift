// AdminProfileView.swift
// Task X4 (Sarah Aljannusani): the staff account's Profile tab. It's a work page, not a copy
// of the member Profile (31 Dec):
//
//   Who you are     · name, email, Administrator / Super admin and what that role looks after
//   Action log      · administrators: opens everything they did, nothing is listed out here.
//                     Not for the super admin: admins are in Accounts, everyone's log in Manage.
//   Sign-in & lock  · App lock and Change password, right here. No Benah PIN (31 Dec): an
//                     admin's App lock opens with Face ID or the phone's passcode.
//   Sign out
//
// The icon at the top right opens Preferences (appearance and the admin's notifications).
// No groups, money or phone number, and no "What Benah keeps": that's about members.

import SwiftUI

struct AdminProfileView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    @State private var confirmSignOut = false
    @State private var showPreferences = false

    var body: some View {
        List {
            Section {
                HStack(alignment: .top) {
                    AdminHeader(overline: "Your account", title: "Profile")
                    // Same icon as the member Profile: it opens Preferences.
                    Button { showPreferences = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.title3)
                            .foregroundStyle(Color.benah.brandNavy)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Preferences")
                }
                .adminListHeaderRow()
            }
            whoIAm
            if !isSuperAdmin { actionLogSection }
            securitySection
            Section {
                Button { confirmSignOut = true } label: {
                    ProfileRow(icon: .logout, title: "Sign out", isDestructive: true)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Profile")
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showPreferences) { PreferencesView(showsMemberNotifications: false) }
        .alert("Sign out of Benah?", isPresented: $confirmSignOut) {
            Button("Sign out", role: .destructive) { Task { await session.signOut() } }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Who you are

    private var whoIAm: some View {
        Section {
            HStack(spacing: Space.s16) {
                AvatarView(initials: session.currentUser?.initials ?? "?", tone: .navy, size: .large)
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text(session.currentUser?.fullName ?? "Administrator")
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                    if let email = session.currentUser?.email, !email.isEmpty {
                        // One line: a long address gets a little smaller, then "benah…@gmail.com".
                        Text(email)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .truncationMode(.middle)
                    }
                    StatusBadge(isSuperAdmin ? "Super admin" : "Administrator", tone: .brand)
                    // What the role looks after, short enough for one line on the smallest iPhone.
                    Text(isSuperAdmin ? "Reports, accounts, groups, admins" : "Reports, accounts and groups")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Space.s8)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Action log (administrators)

    private var actionLogSection: some View {
        Section {
            NavigationLink { AdminActionLogView() } label: {
                ProfileRow(icon: .clock, title: "Action log", subtitle: "What you did and when")
            }
        }
    }

    // MARK: Sign-in & lock

    /// One tap closer than for members: no page in between.
    private var securitySection: some View {
        Section {
            Toggle(isOn: Binding(get: { session.appLockOn }, set: { on in Task { await setLock(on) } })) {
                ProfileRow(icon: .shield, title: "App lock", subtitle: "Ask for \(unlockName) to open Benah")
            }
            .disabled(!BiometricService.canLock)
            NavigationLink { ChangePasswordView() } label: {
                rowLabel(icon: "key", title: "Change password", subtitle: "Choose a new password")
            }
        } header: {
            Text("Sign-in & lock")
        } footer: {
            Text(BiometricService.canLock
                 ? "When App lock is on, Benah asks every time you open it or come back to it."
                 : "Set a passcode on your iPhone to use App lock.")
        }
    }

    /// Looks like ProfileRow, for an icon Benah's own set doesn't have.
    private func rowLabel(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: Space.s12) {
            Image(systemName: icon)
                .foregroundStyle(Color.benah.brandNavy)
                .frame(width: 32, height: 32)
                .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(subtitle)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var unlockName: String {
        BiometricService.isAvailable ? "\(BiometricService.available.name) or your passcode" : "your passcode"
    }

    /// Asks for Face ID or the phone's passcode first, both to turn it on and to turn it off.
    private func setLock(_ on: Bool) async {
        let ok = await BiometricService.unlock(reason: on ? "Turn on App lock." : "Turn off App lock.")
        if ok { await session.setAppLock(on) }
    }
}
