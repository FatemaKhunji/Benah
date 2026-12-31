// AdminPreferencesView.swift
// Task X4 (Sarah Aljannusani): Profile → the icon at the top right, for administrators:
// Appearance, saved on this phone like the members'.
//
// No notification switches (31 Dec): what an admin has to act on always pops up, and what's
// only information waits quietly in the bell (see AdminAlert.needsAnAdmin).

import SwiftUI

struct AdminPreferencesView: View {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    var body: some View {
        List {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Preferences")
        .navigationBarTitleDisplayMode(.inline)
    }
}
