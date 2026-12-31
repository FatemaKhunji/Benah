// AdminProfileView.swift
// Task X4 (Sarah Aljannusani): the staff account's Profile tab. It's a work page, not a copy
// of the member Profile (31 Dec):
//
//   Who you are     · name, email, Administrator / Super admin and what that role looks after
//   Your actions    · administrators: the latest things they did, then their whole action log
//                     Not for the super admin: admins are in Accounts, everyone's log in Manage.
//   Sign-in & lock  · App lock, Benah PIN, Change password, right here
//   Sign out
//
// The icon at the top right opens Preferences (appearance and the admin's notifications).
// No groups, money or phone number, and no "What Benah keeps": that's about members.
//
// 📘 Learning note: who can read which lines
// The security rules let an administrator read only the lines with their own id, so the
// query must ask for exactly those (whereField "adminId"). Asking for everything would be
// refused, even if the app hid the other lines.

import SwiftUI

struct AdminProfileView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    @State private var confirmSignOut = false
    @State private var showPreferences = false
    /// An administrator's own actions, newest first (nil until they're here).
    @State private var myActions: [AdminAction]?
    @State private var loadFailed = false
    // App lock and the PIN
    @State private var hasPIN = false
    @State private var showSetPIN = false
    @State private var pinSheet: PINSheet?

    /// Why the PIN is asked for.
    private enum PINSheet: String, Identifiable {
        case remove, turnOff
        var id: String { rawValue }
    }

    private var uid: String { session.userId ?? "" }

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
            if !isSuperAdmin { myActionsSection }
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
        .navigationDestination(isPresented: $showSetPIN) { SetPINView(turnsOnLock: !hasPIN) }
        .sheet(item: $pinSheet) { sheet in
            ConfirmPINSheet(title: sheet == .remove ? "Enter your PIN to remove it" : "Enter your PIN to turn off App lock",
                            note: sheet == .remove ? "App lock will turn off too." : "Your Benah PIN is removed too.") {
                Task {
                    await session.setAppLock(false)
                    BenahPIN.remove(for: uid)
                    hasPIN = false
                }
            }
        }
        .onAppear { hasPIN = BenahPIN.hasPIN(for: uid) }
        .refreshable { await load() }
        // Runs again each time this page comes back into view, so a new action is there.
        .task(id: isSuperAdmin) { await load() }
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
                        Text(email)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    StatusBadge(isSuperAdmin ? "Super admin" : "Administrator", tone: .brand)
                    // What the role looks after, short enough for one line on the smallest iPhone.
                    Text(isSuperAdmin ? "Reports, accounts, groups, admins" : "Reports, accounts and groups")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Space.s8)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Your actions (administrators)

    private var myActionsSection: some View {
        Section {
            if let myActions {
                if myActions.isEmpty {
                    Text("Nothing yet. Each report, restriction and removal you do is listed here.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                } else {
                    ForEach(myActions.prefix(3)) { actionRow($0) }
                    NavigationLink { AdminActionLogView() } label: {
                        ProfileRow(icon: .clock, title: "Action log",
                                   subtitle: myActions.count == 1 ? "See your 1 action"
                                                                  : "See all your \(myActions.count) actions")
                    }
                }
            } else if loadFailed {
                Text("Couldn't load your actions. Pull down to try again.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            } else {
                AdminSkeletonRows(count: 3, style: .log)
            }
        } header: {
            Text("Your actions")
        } footer: {
            Text("Only you and the super admin can see these. They can't be changed or deleted.")
        }
    }

    /// What was done, to whom, and the day. No "By …": every line here is their own.
    private func actionRow(_ entry: AdminAction) -> some View {
        let look = LogCategory(entry.kind).look(entry.kind)
        return HStack(alignment: .top, spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(look.tint)
                .frame(width: 36, height: 36)
                .overlay { Image(systemName: look.icon).foregroundStyle(look.color) }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(entry.personName.map { "\($0) · \(entry.targetName)" } ?? entry.targetName)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.s8)
            Text(entry.createdAt.formatted(.dateTime.day().month(.abbreviated)))
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textTertiary)
        }
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        // The super admin's page has no actions on it.
        guard !isSuperAdmin, let me = session.currentUser?.id else { return }
        do {
            let mine = try await session.store.list(AdminAction.self, in: FirestorePath.adminLog,
                                                    whereField: "adminId", equals: me)
            if !Task.isCancelled {
                myActions = mine.sorted { $0.createdAt > $1.createdAt }
                loadFailed = false
            }
        } catch {
            // What was already on screen stays; the message shows only when there's nothing.
            if !Task.isCancelled { loadFailed = true }
        }
    }

    // MARK: Sign-in & lock

    /// The same App lock, PIN and password as everyone, one tap closer: no page in between.
    private var securitySection: some View {
        Section {
            Toggle(isOn: Binding(get: { session.appLockOn }, set: { on in Task { await setLock(on) } })) {
                ProfileRow(icon: .shield, title: "App lock", subtitle: "Ask for \(unlockName) to open Benah")
            }
            .disabled(!BiometricService.canLock)
            Button { showSetPIN = true } label: {
                linkRow(icon: "number.circle", title: hasPIN ? "Change Benah PIN" : "Set a Benah PIN",
                        subtitle: hasPIN ? "\(BenahPIN.length(for: uid)) digits. Used when App lock is on."
                                         : "Open Benah with your own code")
            }
            .buttonStyle(.plain)
            if hasPIN {
                Button("Remove PIN", role: .destructive) { pinSheet = .remove }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.danger)
            }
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

    /// A row that opens a page from a Button, with the same arrow a NavigationLink draws.
    private func linkRow(icon: String, title: String, subtitle: String) -> some View {
        HStack {
            rowLabel(icon: icon, title: title, subtitle: subtitle)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.benah.textTertiary)
        }
        .contentShape(Rectangle())
    }

    /// Looks like ProfileRow, for the icons Benah's own set doesn't have.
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
        let own = hasPIN ? "your PIN" : "your passcode"
        return BiometricService.isAvailable ? "\(BiometricService.available.name) or \(own)" : own
    }

    /// The same steps as the member's Privacy & security: turning it on needs a Benah PIN
    /// first (the lock turns on when the PIN is saved); turning it off asks for the PIN, or
    /// for Face ID / the passcode when there's no PIN.
    private func setLock(_ on: Bool) async {
        if on && !hasPIN { showSetPIN = true; return }
        if !on && hasPIN { pinSheet = .turnOff; return }
        let ok = await BiometricService.unlock(reason: on ? "Turn on App lock." : "Turn off App lock.")
        if ok { await session.setAppLock(on) }
    }
}
