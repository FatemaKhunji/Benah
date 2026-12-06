// ProfileView.swift
// The Profile tab. Content from Figma (Profile, Profile-NewAccount, SignOut);
// layout in grouped sections like the iPhone Settings / Apple Account screen.
//
//   ┌ header: avatar, name, phone, Hosting / Participating
//   ├ Account:  Personal details, Your people
//   ├ Settings: Preferences, Privacy & security
//   ├ Developer (Debug builds only)
//   └ Sign out

import SwiftUI

struct ProfileView: View {
    @Environment(AppSession.self) private var session
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    @State private var viewModel: ProfileViewModel?
    @State private var confirmSignOut = false
    /// Set to true after "Join the pieces"; false = the puzzle plays again.
    @AppStorage("hasJoinedPieces") private var hasJoinedPieces = true

    var body: some View {
        List {
            Section {
                header
            }
            .listRowInsets(EdgeInsets(top: Space.s24, leading: Space.s16, bottom: Space.s16, trailing: Space.s16))

            Section("Account") {
                NavigationLink { PersonalDetailsView() } label: {
                    ProfileRow(icon: .edit, title: "Personal details")
                }
                NavigationLink {
                    ComingSoonView(title: "Your people", icon: .users,
                                   message: "Your people and saved groups.",
                                   note: "Your people task")
                } label: {
                    ProfileRow(icon: .users, title: "Your people",
                               subtitle: viewModel?.peopleSummary ?? "People and saved groups")
                }
            }

            Section("Settings") {
                NavigationLink { PreferencesView() } label: {
                    ProfileRow(icon: .sliders, title: "Preferences",
                               subtitle: session.currentUser?.preferencesSummary(appearance: appearance))
                }
                NavigationLink {
                    ComingSoonView(title: "Privacy & security", icon: .shield,
                                   message: "", note: "To be designed")
                } label: {
                    ProfileRow(icon: .shield, title: "Privacy & security")
                }
            }

            #if DEBUG
            Section {
                NavigationLink("Design system") { DesignSystemGalleryView() }
                NavigationLink("Backend check") { BackendCheckView() }
                // For testing task A1: signs out and plays the first-time intro
                // (Join the pieces → wave → onboarding) again.
                Button("Show onboarding again") {
                    hasJoinedPieces = false
                    session.signOut()
                }
            } header: {
                Text("Developer")
            }
            #endif

            Section {
                Button { confirmSignOut = true } label: {
                    ProfileRow(icon: .logout, title: "Sign out", isDestructive: true)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.large)
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 80) } // room for the floating tab bar
        .alert("Sign out of Benah?", isPresented: $confirmSignOut) {
            Button("Sign out", role: .destructive) { session.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll need a verification code to sign in again. Your groups and activities stay saved.")
        }
        .refreshable { await viewModel?.load() }
        .trackScreen("Profile")
        .task(id: session.userId) {
            let model = ProfileViewModel(session: session)
            viewModel = model
            await model.load()
        }
    }

    // MARK: Header card

    private var header: some View {
        VStack(spacing: Space.s8) {
            AvatarView(initials: session.currentUser?.initials ?? "?", tone: .navy, size: .large)
            Text(session.currentUser?.fullName ?? "New user")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .multilineTextAlignment(.center)
            Text(phoneText)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            // Two numbers side by side with a thin line between them.
            HStack(spacing: 0) {
                statTile(value: viewModel?.hostingCount, label: "Hosting")
                Rectangle()
                    .fill(Color.benah.borderDefault)
                    .frame(width: 1, height: 36)
                statTile(value: viewModel?.participatingCount, label: "Participating")
            }
            .padding(.top, Space.s12)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var phoneText: String {
        let phone = session.currentUser?.phone ?? ""
        return phone.count == 8 ? "+973 \(phone.prefix(4)) \(phone.suffix(4))" : "+973 \(phone)"
    }

    private func statTile(value: Int?, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value.map { "\($0)" } ?? "0")
                .benahFont(.amountM)
                .foregroundStyle(Color.benah.textPrimary)
                .redacted(reason: (viewModel?.isLoading ?? true) ? .placeholder : [])
            Text(label)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textTertiary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// One row: small coloured icon square, title, optional grey subtitle (iOS Settings style).
struct ProfileRow: View {
    let icon: BenahIcon
    let title: String
    var subtitle: String? = nil
    var isDestructive = false

    var body: some View {
        HStack(spacing: Space.s12) {
            BenahIconView(icon, size: 18)
                .foregroundStyle(isDestructive ? Color.benah.danger : Color.benah.brandNavy)
                .frame(width: 32, height: 32)
                .background(isDestructive ? Color.benah.dangerTint : Color.benah.brandNavyTint,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(isDestructive ? Color.benah.danger : Color.benah.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    NavigationStack { ProfileView() }
        .environment(AppSession.preview)
        .environment(ToastCenter())
}
