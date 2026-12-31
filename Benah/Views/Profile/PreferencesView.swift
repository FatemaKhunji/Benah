// PreferencesView.swift
// NotificationSettingsView: Profile → Notifications. The switches are saved in your profile
// (Firestore) and apply straight away, like iOS Settings.
// PreferencesView: the administrator's Preferences (appearance and what the bell shows).
// Members choose the appearance in Profile → Appearance (AppearanceView).

import SwiftUI
import UIKit

// MARK: - Notifications (members)

struct NotificationSettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: PreferencesViewModel?

    var body: some View {
        ScrollView {
            if let viewModel {
                VStack(alignment: .leading, spacing: Space.s8) {
                    permissionNote(viewModel)
                    switches(viewModel)
                    if let error = viewModel.errorMessage {
                        Text(error)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.danger)
                    }
                }
                .padding(Space.s20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .benahScreenBackground()
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Notification settings")
        .onAppear {
            if viewModel == nil { viewModel = PreferencesViewModel(session: session) }
        }
        // Asked again when the person comes back from the iPhone's Settings.
        .task { await refreshPermission() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshPermission() } }
        }
    }

    private func refreshPermission() async {
        if viewModel == nil { viewModel = PreferencesViewModel(session: session) }
        await viewModel?.refreshPermission()
    }

    private func switches(_ viewModel: PreferencesViewModel) -> some View {
        // Grey until the iPhone allows notifications for Benah (and again if it is turned off there).
        let allowed = viewModel.permission == .allowed
        let groupsOn = NotificationTopic.groups.map { viewModel.isOn($0) }
        return VStack(alignment: .leading, spacing: Space.s8) {
            PreferencesCard {
                PreferencesSwitch(title: "All notifications", subtitle: nil,
                                  isOn: Binding(get: { viewModel.allNotificationsOn },
                                                set: { on in Task { await viewModel.setAllNotifications(on) } })) {
                    PreferencesIcon(name: "bell")
                }
            }
            // Hidden while everything is off.
            if viewModel.allNotificationsOn {
                PreferencesCard {
                    PreferencesSwitch(title: NotificationTopic.monthlyLimit.title, subtitle: nil,
                                      isOn: viewModel.binding(.monthlyLimit)) {
                        PreferencesIcon(name: "gauge.with.needle")
                    }
                }
                ForEach(NotificationTopic.groups) { groupCard(viewModel, $0) }
            }
        }
        .disabled(!allowed)
        .opacity(allowed ? 1 : 0.5)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.allNotificationsOn)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: groupsOn)
    }

    /// Jam'iya, Qattah or Lammah. Turning it on opens its types right here; off closes them.
    private func groupCard(_ viewModel: PreferencesViewModel, _ group: NotificationTopic) -> some View {
        PreferencesCard {
            PreferencesSwitch(title: group.title, subtitle: nil,
                              isOn: viewModel.binding(group)) { GroupTopicIcon(group: group) }
            if viewModel.isOn(group) {
                ForEach(group.types) { topic in
                    Divider()
                    Toggle(isOn: viewModel.binding(topic)) {
                        Text(topic.title)
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    .tint(Color.benah.brandNavy)
                    .padding(.vertical, Space.s12)
                    .padding(.leading, 32 + Space.s12) // under the group's name
                }
            }
        }
    }

    /// Why the switches are grey, and the button that fixes it.
    @ViewBuilder
    private func permissionNote(_ viewModel: PreferencesViewModel) -> some View {
        switch viewModel.permission {
        case .notAsked:
            noteCard("Allow notifications so Benah can tell you about invitations and payments.",
                     button: "Allow notifications") { Task { await viewModel.allowNotifications() } }
        case .denied:
            noteCard("Notifications are turned off for Benah in your iPhone Settings.",
                     button: "Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        case .unknown, .allowed:
            EmptyView()
        }
    }

    private func noteCard(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(text)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            Button(button, action: action)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.brandNavy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s16)
        .background(Color.benah.bgSurface,
                    in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
}

// MARK: - Preferences (administrators)

/// Administrators have no payment, turn or Lammah alerts to switch (task X4). They get the
/// appearance and their own switches (what the bell on the Overview shows).
struct PreferencesView: View {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    @AppStorage(AdminNoticePrefs.resolvedKey) private var noticeResolved = true
    @AppStorage(AdminNoticePrefs.pausesKey) private var noticePauses = true
    @AppStorage(AdminNoticePrefs.announcementsKey) private var noticeAnnouncements = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                appearanceSection
                notificationsSection
            }
            .padding(Space.s20)
            .padding(.bottom, 80) // room for the admin's tab bar
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Preferences")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Preferences")
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Appearance")
            PreferencesCard {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.vertical, Space.s12)
            }
        }
    }

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Notifications")
            PreferencesCard {
                PreferencesSwitch(title: "Handled by other admins",
                                  subtitle: "When another admin resolves a report or answers a question",
                                  isOn: $noticeResolved) { PreferencesIcon(name: "checkmark.circle") }
                Divider()
                PreferencesSwitch(title: "Pauses that ended",
                                  subtitle: "When a paused feature is working again",
                                  isOn: $noticePauses) { PreferencesIcon(name: "pause.circle") }
                Divider()
                PreferencesSwitch(title: "Announcements that ended",
                                  subtitle: "When an announcement ends by itself",
                                  isOn: $noticeAnnouncements) { PreferencesIcon(name: "megaphone") }
            }
            Text("New reports, appeals and questions are always in Needs you.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .benahFont(.labelM)
            .foregroundStyle(Color.benah.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Shared pieces

/// A white rounded box that holds rows.
private struct PreferencesCard<Content: View>: View {
    @ViewBuilder let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, Space.s16)
            .background(Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
}

/// An icon, a title, maybe a description, and a switch.
private struct PreferencesSwitch<Icon: View>: View {
    let title: String
    let subtitle: String?
    let isOn: Binding<Bool>
    @ViewBuilder let icon: Icon

    var body: some View {
        Toggle(isOn: isOn) {
            HStack(spacing: Space.s12) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                }
            }
        }
        .tint(Color.benah.brandNavy)
        .padding(.vertical, Space.s12)
    }
}

/// A navy icon in a small tinted square.
private struct PreferencesIcon: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.body)
            .foregroundStyle(Color.benah.brandNavy)
            .frame(width: 32, height: 32)
            .background(Color.benah.brandNavyTint,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// The group's own icon, in its own colour.
private struct GroupTopicIcon: View {
    let group: NotificationTopic

    var body: some View {
        if let module = group.module {
            BenahIconView(icon(of: module), size: 18)
                .foregroundStyle(module.color)
                .frame(width: 32, height: 32)
                .background(module.tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    private func icon(of module: Module) -> BenahIcon {
        switch module {
        case .jamiya: .jamiya
        case .qattah: .qattah
        case .lammah: .lammah
        }
    }
}

private extension PreferencesViewModel {
    // 📘 Learning note: a custom Binding
    // A Toggle needs a Binding (get + set). Here "set" saves to the profile instead of
    // changing a local variable, and "get" reads the saved value back.
    func binding(_ topic: NotificationTopic) -> Binding<Bool> {
        Binding(get: { self.isOn(topic) },
                set: { on in Task { await self.set(topic, on: on) } })
    }
}
