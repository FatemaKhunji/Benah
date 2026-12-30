// AdminProfileView.swift
// The staff account's Profile tab: who you are (name, role, phone, email), then what an
// administrator needs: Privacy & security (App lock, Benah PIN, password), the Preferences
// icon at the top right (appearance and the admin's notifications, like the member Profile)
// and Sign out. No groups, money or phone number here.
//
// 📘 Learning note: reusing screens
// Privacy & security and Preferences are the same screens members use.
// `PrivacySecurityView(showsDelete: false)` hides "Delete account", because only member
// accounts can be deleted from the app.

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
            Section {
                VStack(spacing: Space.s8) {
                    AvatarView(initials: session.currentUser?.initials ?? "?", tone: .navy, size: .large)
                    Text(session.currentUser?.fullName ?? "Administrator")
                        .benahFont(.title2)
                        .foregroundStyle(Color.benah.textPrimary)
                    if let email = session.currentUser?.email, !email.isEmpty {
                        Text(email)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    StatusBadge(isSuperAdmin ? "Super admin" : "Administrator", tone: .brand)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            .listRowInsets(EdgeInsets(top: Space.s24, leading: Space.s16, bottom: Space.s16, trailing: Space.s16))

            Section("Settings") {
                NavigationLink { PrivacySecurityView(showsDelete: false) } label: {
                    ProfileRow(icon: .shield, title: "Privacy & security",
                               subtitle: session.appLockOn ? "App lock is on" : "App lock is off")
                }
            }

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
}
