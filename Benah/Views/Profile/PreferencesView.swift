// PreferencesView.swift
// Profile → Preferences (opened from the icon at the top right of Profile).
// Language and notification switches are saved in your profile (Firestore);
// Appearance is saved on this phone. Changes apply straight away, like iOS Settings.

import SwiftUI
import UIKit

struct PreferencesView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    @State private var viewModel: PreferencesViewModel?
    /// false for administrators (task X4): no payment, turn or Lammah alerts to switch;
    /// they get their own switches instead (what the bell on the Overview shows).
    var showsMemberNotifications = true
    @AppStorage(AdminNoticePrefs.resolvedKey) private var noticeResolved = true
    @AppStorage(AdminNoticePrefs.pausesKey) private var noticePauses = true
    @AppStorage(AdminNoticePrefs.announcementsKey) private var noticeAnnouncements = true

    var body: some View {
        ScrollView {
            if let viewModel {
                VStack(alignment: .leading, spacing: Space.s24) {
                    appearanceSection
                    if showsMemberNotifications {
                        notificationsSection(viewModel)
                    } else {
                        adminNotificationsSection
                    }
                    if let error = viewModel.errorMessage {
                        Text(error)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.danger)
                    }
                }
                .padding(Space.s20)
                .padding(.bottom, showsMemberNotifications ? 0 : 80) // room for the admin's tab bar
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .benahScreenBackground()
        .navigationTitle("Preferences")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Preferences")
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

    // MARK: Sections

    /// The administrator's notifications: the lines the bell on the Overview shows.
    private var adminNotificationsSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Notifications")
            card {
                toggleRow(icon: "checkmark.circle", title: "Handled by other admins",
                          subtitle: "When another admin resolves a report or answers a question",
                          isOn: $noticeResolved)
                Divider()
                toggleRow(icon: "pause.circle", title: "Pauses that ended",
                          subtitle: "When a paused feature is working again",
                          isOn: $noticePauses)
                Divider()
                toggleRow(icon: "megaphone", title: "Announcements that ended",
                          subtitle: "When an announcement ends by itself",
                          isOn: $noticeAnnouncements)
            }
            Text("New reports, appeals and questions are always in Needs you.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Appearance")
            card {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.vertical, Space.s12)
            }
        }
    }
    
    private func notificationsSection(_ viewModel: PreferencesViewModel) -> some View {
        // Grey until the iPhone allows notifications for Benah (and again if it is turned off there).
        let allowed = viewModel.permission == .allowed
        return VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Notifications")
            permissionNote(viewModel)
            VStack(alignment: .leading, spacing: Space.s8) {
                card {
                    toggleRow(icon: "bell", title: "All notifications", subtitle: nil,
                              isOn: Binding(get: { viewModel.allNotificationsOn },
                                            set: { on in Task { await viewModel.setAllNotifications(on) } }))
                }
                card {
                    ForEach(Array(NotificationTopic.allCases.enumerated()), id: \.element.id) { index, topic in
                        if index > 0 { Divider() }
                        toggleRow(icon: icon(for: topic), title: topic.title, subtitle: topic.subtitle,
                                  isOn: topicBinding(viewModel, topic))
                    }
                }
            }
            .disabled(!allowed)
            .opacity(allowed ? 1 : 0.5)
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

    // MARK: Pieces

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .benahFont(.labelM)
            .foregroundStyle(Color.benah.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    /// A white rounded box that holds rows.
    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, Space.s16)
            .background(Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    /// A tappable choice card (language or appearance); the chosen one has a navy border.
    private func optionCard<Preview: View>(isSelected: Bool, label: String,
                                           action: @escaping () -> Void,
                                           @ViewBuilder preview: () -> Preview) -> some View {
        Button(action: action) {
            VStack(spacing: Space.s8) {
                preview()
                HStack(spacing: 4) {
                    Text(verbatim: label).benahFont(.bodyMStrong)
                    if isSelected {
                        Image(systemName: "checkmark").font(.caption.bold())
                    }
                }
            }
            .foregroundStyle(Color.benah.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.s12)
            .background(isSelected ? Color.benah.brandNavyTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.benah.brandNavy : Color.benah.borderStrong,
                                  lineWidth: isSelected ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A small light, dark or half-and-half box that shows how each Appearance looks.
    @ViewBuilder
    private func appearancePreview(_ option: AppAppearance) -> some View {
        let dark = Color(white: 0.17)
        switch option {
        case .system: swatch(.white, dark)
        case .light: swatch(.white, .white)
        case .dark: swatch(dark, dark)
        }
    }

    private func swatch(_ left: Color, _ right: Color) -> some View {
        HStack(spacing: 0) {
            left
            right
        }
        .frame(height: 36)
        .padding(.horizontal, Space.s12)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.benah.borderDefault, lineWidth: 1)
                .padding(.horizontal, Space.s12)
        }
    }

    private func toggleRow(icon: String, title: String, subtitle: String?,
                           isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: Space.s12) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 32, height: 32)
                    .background(Color.benah.brandNavyTint,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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

    private func icon(for topic: NotificationTopic) -> String {
        switch topic {
        case .paymentReminders: "creditcard"
        case .invitations: "person.badge.plus"
        case .lammahUpdates: "calendar"
        case .swapRequests: "arrow.left.arrow.right"
        case .collectionUpdates: "banknote"
        }
    }
    
    // 📘 Learning note: a custom Binding
    // A Toggle needs a Binding (get + set). Here "set" saves to the profile instead of
    // changing a local variable, and "get" reads the saved value back.
    private func topicBinding(_ viewModel: PreferencesViewModel, _ topic: NotificationTopic) -> Binding<Bool> {
        Binding(get: { viewModel.isOn(topic) },
                set: { on in Task { await viewModel.set(topic, on: on) } })
    }
}
