// PermissionsView.swift
// Shown once, right after creating an account (or the first log in on this phone):
// explains why Benah wants Contacts and Notifications, then shows iOS's own pop-ups.
// Each one is asked here only, so creating or joining a Jam'iya never stops for a pop-up.
// The answer can be changed later in iOS Settings.

import SwiftUI
import UserNotifications

struct PermissionsView: View {
    let onDone: () -> Void

    @Environment(AppSession.self) private var session
    @State private var contacts: PhoneContacts.Access = PhoneContacts.access
    @State private var notificationsAsked = false
    @State private var notificationsAllowed = false
    @State private var isWorking = false

    private var allAnswered: Bool { contacts != .notAsked && notificationsAsked }

    var body: some View {
        AuthScaffold(showsBack: false, content: {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Two quick things")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Benah works best with these. You can change them anytime in Settings.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(.top, Space.s24)

            VStack(spacing: Space.s12) {
                row(icon: .users,
                    title: "Contacts",
                    text: "See which friends are on Benah and invite them. Your contacts aren't saved or shared.",
                    state: contacts == .notAsked ? nil : (contacts != .denied))
                row(icon: .bell,
                    title: "Notifications",
                    text: "Get invitations, payment reminders and turn swaps as they happen.",
                    state: notificationsAsked ? notificationsAllowed : nil)
            }
        }, actions: {
            Button {
                Task { await askNext() }
            } label: {
                if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text(allAnswered ? "Continue" : "Allow") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isWorking)

            if !allAnswered {
                Button("Not now", action: onDone)
                    .buttonStyle(.benah(.tertiary))
            }
        })
        .task {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            notificationsAsked = status != .notDetermined
            notificationsAllowed = await NotificationPermission.isAllowed()
            // Both already answered on this phone: nothing to explain.
            if allAnswered { onDone() }
        }
    }

    /// One pop-up per tap, in order: Contacts, then Notifications, then done.
    private func askNext() async {
        if allAnswered { onDone(); return }
        isWorking = true
        defer { isWorking = false }
        if contacts == .notAsked {
            contacts = await PhoneContacts.requestAccessIfNeeded()
            if contacts == .notAsked { contacts = .denied } // dismissed without an answer
        }
        if !notificationsAsked {
            notificationsAllowed = await NotificationPermission.requestIfNeeded()
            notificationsAsked = true
            if let uid = session.userId { await DeviceRegistry.register(userId: uid, store: session.store) }
        }
    }

    /// state: nil = not asked yet, true = allowed, false = off.
    private func row(icon: BenahIcon, title: String, text: String, state: Bool?) -> some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(icon, size: 20)
                .foregroundStyle(Color.benah.brandNavy)
                .frame(width: 44, height: 44)
                .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    if let state {
                        Text(state ? "Allowed" : "Off")
                            .benahFont(.captionStrong)
                            .foregroundStyle(state ? Color.benah.success : Color.benah.textTertiary)
                    }
                }
                Text(text).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
