// AdminRootView.swift
// Task X1 (Sarah Aljannusani): what a staff account sees after logging in.
//
// Staff log in on the SAME Log in screen as everyone else ("Log in with email instead").
// RootView checks the profile: role "admin" opens these tabs instead of the member tabs.
// Nobody can become an admin from the app: admin accounts are only created in the Firebase
// console (Authentication user + users/{uid} with role "admin" + admins/{uid}), and the
// rules stop a user from changing their own role.
//
//   Overview  · numbers, chart and reports that need attention   (X1)
//   Reports   · handle "Report a problem"                          (X2)
//   Accounts  · find people, restrict / unrestrict                 (X3)
//   Groups    · every Jam'iya, Lammah and Qattah, from the Overview numbers (X3)
//   Manage    · feature status, announcements, action log          (later)
//   Profile   · name, Administrator badge, appearance, sign out    (X4)

import SwiftUI

enum AdminTab: String, CaseIterable, Identifiable {
    case overview, reports, accounts, manage, profile
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .overview: "Overview"
        case .reports: "Reports"
        case .accounts: "Accounts"
        case .manage: "Manage"
        case .profile: "Profile"
        }
    }

    /// Benah's own line icons, like the member tab bar (not the filled system ones).
    var icon: BenahIcon {
        switch self {
        case .overview: .home
        case .reports: .flag
        case .accounts: .users
        case .manage: .sliders
        case .profile: .user
        }
    }
}

struct AdminRootView: View {
    @State private var selection: AdminTab = .overview
    /// Which accounts the Accounts tab shows (the Overview's "Restricted" number opens it filtered).
    @State private var accountsFilter: AccountFilter = .all
    /// Bumped when the open tab is tapped again: that tab goes back to its first screen
    /// (same as the member tabs).
    @State private var stackIDs: [AdminTab: Int] = [:]

    var body: some View {
        ZStack(alignment: .bottom) {
            // The system TabView keeps each tab alive; its own bar is hidden and the floating
            // Benah bar is drawn instead, exactly like MainTabView.
            TabView(selection: $selection) {
                ForEach(AdminTab.allCases) { tab in
                    NavigationStack { screen(for: tab) }
                        // Room for the floating bar under every screen of the tab.
                        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
                        .id(stackIDs[tab, default: 0])
                        .tag(tab)
                        .toolbar(.hidden, for: .tabBar)
                }
            }
            .tint(Color.benah.brandNavy)

            AdminTabBar(selection: $selection) { tab in stackIDs[tab, default: 0] += 1 }
                .padding(.bottom, Space.s4)
        }
        .ignoresSafeArea(.keyboard)
    }

    @ViewBuilder
    private func screen(for tab: AdminTab) -> some View {
        switch tab {
        case .overview:
            AdminOverviewView(selectedTab: $selection, accountsFilter: $accountsFilter)
        case .reports:
            ComingSoonView(title: "Reports", icon: .flag,
                           message: "Read each report and choose: no action, a warning, or restrict the account.",
                           note: "X2")
        case .accounts:
            AdminAccountsView(filter: $accountsFilter)
        case .manage:
            ComingSoonView(title: "Manage", icon: .sliders,
                           message: "Pause a feature in an emergency, post announcements and read the action log.",
                           note: "Coming next")
        case .profile:
            AdminProfileView()
        }
    }
}

/// The floating glass bar, the same as BenahTabBar but with the admin's five tabs.
struct AdminTabBar: View {
    @Binding var selection: AdminTab
    var onReselect: (AdminTab) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AdminTab.allCases) { tab in
                let isActive = tab == selection
                Button {
                    if tab == selection { onReselect(tab) } else { selection = tab }
                } label: {
                    VStack(spacing: 2) {
                        BenahIconView(tab.icon, size: 22)
                        Text(tab.title).benahFont(.labelS).lineLimit(1)
                    }
                    .foregroundStyle(isActive ? Color.benah.brandNavy : Color.benah.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background {
                        if isActive { Capsule().fill(Color.benah.brandNavyTint) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background {
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color.benah.bgGlass)
            }
        }
        .overlay { Capsule().strokeBorder(Color.benah.borderDefault, lineWidth: 1) }
        .elevation(.raised)
        .padding(.horizontal, Space.s16)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: selection)
    }
}
