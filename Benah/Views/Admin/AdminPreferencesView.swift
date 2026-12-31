// AdminPreferencesView.swift
// Task X4 (Sarah Aljannusani): Profile → the icon at the top right, for administrators.
// Appearance (saved on this phone, like the members') and which pop-ups to get (31 Dec).
//
// Switching a pop-up off stops only the pop-up: the report is still in Needs you and Reports,
// and the line is still in the bell, so no work gets lost.
//
// 📘 Learning note: where the choice is saved
// In the admin's own profile, in the same field as the members' switched-off topics. So it
// follows the admin to another phone, and two admins who share a phone keep their own choices.

import SwiftUI
import UIKit

struct AdminPreferencesView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    /// What the iPhone itself says about notifications for Benah.
    @State private var permission: PreferencesViewModel?
    /// The switches as they look now. Kept here so two quick taps both count while the first
    /// one is still being saved.
    @State private var off: Set<AdminNotice.Kind> = []
    @State private var error: String?

    var body: some View {
        List {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            permissionNote
            Section {
                ForEach(AdminNotice.Kind.popUps(superAdmin: isSuperAdmin), id: \.self) { kind in
                    Toggle(isOn: Binding(get: { !off.contains(kind) },
                                         set: { on in set(kind, on: on) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.popUpTitle)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text(kind.popUpSubtitle)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
                .disabled(isBlocked)
                if let error {
                    Text(error)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                }
            } header: {
                Text("Pop-ups")
            } footer: {
                Text("Off stops only the pop-up. You still find everything in Overview.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Preferences")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { off = session.currentUser?.popUpsOff ?? [] }
        .task { await refreshPermission() }
        // Asked again when the admin comes back from the iPhone's Settings.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshPermission() } }
        }
    }

    /// The iPhone doesn't let Benah show anything, so the switches can't do anything either.
    private var isBlocked: Bool {
        permission?.permission == .denied || permission?.permission == .notAsked
    }

    @ViewBuilder private var permissionNote: some View {
        if isBlocked {
            Section {
                Text("Your iPhone doesn't allow Benah to show notifications.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                if permission?.permission == .notAsked {
                    Button("Allow notifications") { Task { await permission?.allowNotifications() } }
                } else {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            }
        }
    }

    private func refreshPermission() async {
        let model = permission ?? PreferencesViewModel(session: session)
        permission = model
        await model.refreshPermission()
    }

    /// Saved straight away, like iOS Settings.
    private func set(_ kind: AdminNotice.Kind, on: Bool) {
        if on { off.remove(kind) } else { off.insert(kind) }
        let wanted = off
        Task {
            guard var user = session.currentUser else { return }
            user.popUpsOff = wanted
            do {
                try await session.saveProfile(user)
                error = nil
            } catch {
                self.error = "Couldn't save. Try again."
                off = session.currentUser?.popUpsOff ?? []
            }
        }
    }
}
