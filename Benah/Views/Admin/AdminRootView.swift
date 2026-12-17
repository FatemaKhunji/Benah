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
//   Manage    · feature status, announcements, action log          (later)
//   Profile   · name, Administrator badge, appearance, sign out    (X4)

import SwiftUI

enum AdminTab: Hashable {
    case overview, reports, accounts, manage, profile
}

struct AdminRootView: View {
    @State private var selection: AdminTab = .overview

    var body: some View {
        TabView(selection: $selection) {
            Tab("Overview", systemImage: "square.grid.2x2", value: AdminTab.overview) {
                NavigationStack { AdminOverviewView(selectedTab: $selection) }
            }
            Tab("Reports", systemImage: "flag", value: AdminTab.reports) {
                NavigationStack {
                    ComingSoonView(title: "Reports", icon: .flag,
                                   message: "Read each report and choose: no action, a warning, or restrict the account.",
                                   note: "X2")
                }
            }
            Tab("Accounts", systemImage: "person.2", value: AdminTab.accounts) {
                NavigationStack {
                    ComingSoonView(title: "Accounts", icon: .users,
                                   message: "Find anyone on Benah by name or number, and restrict or unrestrict them.",
                                   note: "X3")
                }
            }
            Tab("Manage", systemImage: "slider.horizontal.3", value: AdminTab.manage) {
                NavigationStack {
                    ComingSoonView(title: "Manage", icon: .sliders,
                                   message: "Pause a feature in an emergency, post announcements and read the action log.",
                                   note: "Coming next")
                }
            }
            Tab("Profile", systemImage: "person.crop.circle", value: AdminTab.profile) {
                NavigationStack { AdminProfileView() }
            }
        }
        .tint(Color.benah.brandNavy)
    }
}
