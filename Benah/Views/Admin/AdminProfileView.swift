// AdminProfileView.swift
// Task X4 (Sarah Aljannusani), first version: the staff account's Profile tab.
// No groups or money here, only who you are, appearance and Sign out.

import SwiftUI

struct AdminProfileView: View {
    @Environment(AppSession.self) private var session
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    @State private var confirmSignOut = false

    var body: some View {
        List {
            Section {
                AdminHeader(overline: "Your account", title: "Profile")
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
                    StatusBadge("Administrator", tone: .brand)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            .listRowInsets(EdgeInsets(top: Space.s24, leading: Space.s16, bottom: Space.s16, trailing: Space.s16))

            Section("Settings") {
                NavigationLink { PreferencesView(showsMemberNotifications: false) } label: {
                    ProfileRow(icon: .sliders, title: "Preferences",
                               subtitle: "\(session.currentUser?.language == .arabic ? "العربية" : "English") · \(appearance.title)")
                }
            }

            Section {
                Button { confirmSignOut = true } label: {
                    ProfileRow(icon: .logout, title: "Sign out", isDestructive: true)
                }
            } footer: {
                Text("Staff accounts are created only in the Firebase console. To use Benah as a member, sign out and log in with your own mobile number. Forgot your password? Use \"Forgot your password?\" on the Log in screen with your email.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Profile")
        .toolbar(.hidden, for: .navigationBar)
        .alert("Sign out of Benah?", isPresented: $confirmSignOut) {
            Button("Sign out", role: .destructive) { Task { await session.signOut() } }
            Button("Cancel", role: .cancel) {}
        }
    }
}
