// HomeComponents.swift
// Small building blocks used by the Home screen (H1) and the Notifications list (H2).
// Each one matches a named layer in Figma.
//
//   ModuleTile        "Module tile · Jam'iya"          coloured tile with icon, name, count
//   PersonFace        "Face · Maryam"                  56 pt avatar + first name
//   AddPersonFace     "Face · Add"                     the "+" circle at the start of Your people
//   ActivityRow       "List row · Family Winter Camp"  icon box, title, subtitle, badge, chevron
//   NotificationRow   "Notification · …"               unread dot, icon/avatar, text, buttons
//   ModuleSegmentedControl  "Segmented control"        All / Jam'iya / Lammah / Qattah

import SwiftUI

// MARK: - Module tile

struct ModuleTile: View {
    let module: Module
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                // White rounded "icon box" with the module icon inside.
                BenahIconView(module.icon, size: 18)
                    .foregroundStyle(module.color)
                    .frame(width: 36, height: 36)
                    .background(Color.benah.bgSurface,
                                in: RoundedRectangle(cornerRadius: 11.25, style: .continuous))

                VStack(alignment: .leading, spacing: 0) {
                    Text(module.displayName)
                        .benahFont(.title3)
                        .foregroundStyle(module.color)
                    Text(subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(module.tint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(module.displayName), \(subtitle)")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Your people

struct PersonFace: View {
    let person: Person

    /// "Maryam Ali" → "Maryam"
    private var firstName: String {
        person.name.split(separator: " ").first.map(String.init) ?? person.name
    }

    var body: some View {
        VStack(spacing: 6) {
            AvatarView(initials: person.initials, size: .large)
            Text(firstName)
                .font(.custom("Inter-Regular", size: 12, relativeTo: .caption))
                .foregroundStyle(Color.benah.textSecondary)
                .lineLimit(1)
        }
        .frame(width: 56)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(person.name)
    }
}

struct AddPersonFace: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                BenahIconView(.plus, size: 20)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 56, height: 56)
                    .background(Color.benah.brandNavyTint, in: Circle())
                Text("Add")
                    .font(.custom("Inter-Regular", size: 12, relativeTo: .caption))
                    .foregroundStyle(Color.benah.brandNavy)
            }
            .frame(width: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a person")
    }
}

// MARK: - In progress row

struct ActivityRow: View {
    let activity: HomeActivity
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                BenahIconView(activity.icon, size: 20)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.brandNavyTint,
                                in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(activity.title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(activity.subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

                StatusBadge(activity.badge, tone: activity.badgeTone)
                    .fixedSize()

                BenahIconView(.chevron, size: 18)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(.vertical, Space.s12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(activity.module.displayName)")
    }
}

// MARK: - Notification row

struct NotificationRow: View {
    let notification: AppNotification
    let detail: String
    let showsAnswerButtons: Bool
    let onOpen: () -> Void
    let onAnswer: (_ accept: Bool) -> Void

    /// "Yousif Al-Mahroos wants to join…" → "YA". Only for notifications about a person.
    private var personInitials: String? {
        switch notification.kind {
        case .joinRequest, .invitation, .invitationDeclined, .requestApproved, .requestDeclined,
             .swapRequest, .swapAccepted, .swapDeclined, .paymentReceived:
            // The title starts with the person's full name, e.g. "Hasan Jaffar invited you…".
            let words = notification.title.split(separator: " ").prefix(2)
            guard words.count == 2 else { return nil }
            return words.compactMap(\.first).map(String.init).joined()
        default:
            return nil
        }
    }

    /// Icon used when the notification is not about a person.
    private var icon: BenahIcon {
        switch notification.kind {
        case .voteOpen, .voteResults: .vote
        case .paymentDue, .reminder: .clock
        case .planConfirmed: .calendar
        case .accountLimited, .accountRestored: .shield
        case .general: notification.module?.icon ?? .bell
        default: notification.module?.icon ?? .bell
        }
    }

    private var acceptTitle: String {
        notification.kind == .joinRequest ? "Approve" : "Accept"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: Space.s12) {
                    // Unread dot (an empty space of the same width when read, so rows line up).
                    Circle()
                        .fill(notification.isRead ? Color.clear : Color.benah.brandNavy)
                        .frame(width: 8, height: 8)
                        .frame(width: 10, height: 40)

                    leading

                    VStack(alignment: .leading, spacing: 2) {
                        Text(notification.title)
                            .benahFont(notification.isRead ? .bodyM : .bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(detail)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    BenahIconView(.chevron, size: 18)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(notification.isRead ? "" : "Unread")

            if showsAnswerButtons {
                HStack(spacing: Space.s8) {
                    // The label stretches, so each small button takes half the width.
                    Button { onAnswer(false) } label: {
                        Text("Decline").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.benah(.secondary, size: .small))
                    Button { onAnswer(true) } label: {
                        Text(acceptTitle).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.benah(.primary, size: .small))
                }
            }
        }
        .benahCard()
    }

    @ViewBuilder
    private var leading: some View {
        if let personInitials {
            AvatarView(initials: personInitials)
        } else {
            let module = notification.module
            BenahIconView(icon, size: 20)
                .foregroundStyle(module?.color ?? Color.benah.brandNavy)
                .frame(width: 40, height: 40)
                .background(module?.tint ?? Color.benah.brandNavyTint,
                            in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))
        }
    }
}

// MARK: - Segmented control

/// "All · Jam'iya · Lammah · Qattah". `nil` means All.
struct ModuleSegmentedControl: View {
    @Binding var selection: Module?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Space.s4) {
            segment(nil, title: "All", color: Color.benah.textPrimary)
            ForEach(Module.allCases, id: \.self) { module in
                segment(module, title: module.displayName, color: module.color)
            }
        }
        .padding(Space.s4)
        .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: selection)
    }

    private func segment(_ module: Module?, title: String, color: Color) -> some View {
        let isSelected = selection == module
        return Button { selection = module } label: {
            Text(title)
                .benahFont(.labelM)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Color.benah.bgSurface)
                            .elevation(.card)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
