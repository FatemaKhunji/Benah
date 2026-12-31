// HomeComponents.swift
// Small building blocks used by the Home screen (H1) and the Notifications list (H2).
// Each one matches a named layer in Figma.
//
//   ModuleTile        "Module tile · Jam'iya"          coloured tile with icon, name, small text ("Start something new")
//   ActivityCards     one swipeable card per running group, with dots
//   ComingUpRow       a date tile, what happens and where
//   AddFace           "Face · Add"                     the "+" circle at the start of Your Groups
//   SavedGroupFace    "Your Groups" item                56 pt circle with initials + group name
//   ActivityRow       "List row · Family Winter Camp"  icon box, title, subtitle, badge, chevron
//   NotificationRow   "Notification · …"               unread dot, icon/avatar, text
//   ModuleSegmentedControl  "Segmented control"        All / Jam'iya / Qattah / Lammah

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
                        .foregroundStyle(module.homeText)
                    Text(subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(module.homeMuted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(module.homeTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(module.displayName), \(subtitle)")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Your Groups

/// The navy "+" circle with "Add" under it (Figma "Face · Add").
struct AddFace: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                BenahIconView(.plus, size: 20)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 56, height: 56)
                    .background(Color.benah.navyHomeTint, in: Circle())
                Text("Add")
                    .font(.custom("Inter-Regular", size: 12, relativeTo: .caption))
                    .foregroundStyle(Color.benah.brandNavy)
            }
            .frame(width: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a list")
    }
}

struct SavedGroupFace: View {
    let group: SavedGroup

    var body: some View {
        VStack(spacing: 6) {
            AvatarView(initials: group.name.initials, size: .large)
            Text(group.name)
                .font(.custom("Inter-Regular", size: 12, relativeTo: .caption))
                .foregroundStyle(Color.benah.textSecondary)
                .nameUnderPicture()
            Text(group.countText)
                .font(.custom("Inter-Regular", size: 11, relativeTo: .caption2))
                .foregroundStyle(Color.benah.textTertiary)
                .lineLimit(1)
        }
        .frame(width: 72)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(group.name), \(group.countText)")
    }
}

/// A Lammah's Live group: like a saved list, with a green dot.
struct LiveGroupFace: View {
    let group: LammahLiveGroup

    var body: some View {
        VStack(spacing: 6) {
            AvatarView(initials: group.name.initials, size: .large)
                .overlay(alignment: .bottomTrailing) {
                    Circle()
                        .fill(Color.benah.success)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.benah.bgCanvas, lineWidth: 2))
                }
            Text(group.name)
                .font(.custom("Inter-Regular", size: 12, relativeTo: .caption))
                .foregroundStyle(Color.benah.textSecondary)
                .nameUnderPicture()
            Text("Live group")
                .font(.custom("Inter-Regular", size: 11, relativeTo: .caption2))
                .foregroundStyle(Color.benah.success)
                .lineLimit(1)
        }
        .frame(width: 72)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(group.name), live group")
    }
}

// MARK: - Activity cards

/// One card per group. Swipe for the next; the dots show the place.
struct ActivityCards: View {
    let items: [HomeActivity]
    let onOpen: (HomeActivity) -> Void
    @State private var page = 0

    var body: some View {
        if items.count == 1 {
            ActivityCard(activity: items[0]) { onOpen(items[0]) }
        } else {
            VStack(spacing: Space.s12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s12) {
                        ForEach(items) { activity in
                            ActivityCard(activity: activity) { onOpen(activity) }
                                // The next card shows at the edge.
                                .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.84, 340) }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled() // cards run to the screen edge
                // From how far it's scrolled, so the last card gets the last dot too.
                .onScrollGeometryChange(for: Int.self) { scroll in
                    let distance = scroll.contentSize.width - scroll.containerSize.width
                    guard distance > 0 else { return 0 }
                    let part = min(max(scroll.contentOffset.x / distance, 0), 1)
                    return Int((part * CGFloat(items.count - 1)).rounded())
                } action: { _, new in page = new }

                HStack(spacing: 6) {
                    ForEach(items.indices, id: \.self) { index in
                        Capsule()
                            .fill(index == page ? Color.benah.brandNavy : Color.benah.borderStrong)
                            .frame(width: index == page ? 20 : 7, height: 7)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: page)
                .accessibilityHidden(true)
            }
        }
    }
}

struct ActivityCard: View {
    let activity: HomeActivity
    let action: () -> Void

    private static let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    ModuleIconTile(module: activity.module)
                    Text(activity.module.displayName)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(activity.module.homeText)
                    Spacer()
                    BenahIconView(.chevron, size: 18)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                HStack(spacing: 6) {
                    // Smaller when it's long, so every card stays as tall and nothing is cut.
                    Text(activity.title)
                        .benahFont(.title2)
                        .foregroundStyle(Color.benah.textPrimary)
                        .minimumScaleFactor(0.6)
                    MuteMark(groupId: activity.groupId, style: .title2, color: activity.module.muteMarkColor)
                }
                .padding(.top, Space.s20)
                Text(activity.subtitle)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .minimumScaleFactor(0.8)
                StatusBadge(activity.badge, tone: activity.badgeTone)
                    .padding(.top, Space.s12)
            }
            .lineLimit(1)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(activity.module.homeTint.opacity(0.4), in: Self.shape)
            .overlay { Self.shape.strokeBorder(Color.benah.borderDefault) }
            .contentShape(Self.shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens \(activity.module.displayName)")
    }
}

// MARK: - Coming up

/// "Next 14 days ⌄" beside the title: where the other sections have "See all".
struct ComingUpRangeMenu: View {
    @Binding var selection: ComingUpRange

    var body: some View {
        Menu {
            Picker("Show", selection: $selection) {
                ForEach(ComingUpRange.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            HStack(spacing: Space.s4) {
                Text(selection.rawValue).benahFont(.labelM)
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .foregroundStyle(Color.benah.brandNavy)
            .fixedSize()
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Dates to show")
        .accessibilityValue(selection.rawValue)
    }
}

struct ComingUpRow: View {
    let item: HomeComingUp
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                VStack(spacing: 0) {
                    Text(item.date.formatted(Date.FormatStyle.dateTime.day().inBahrain))
                        .benahFont(.title3)
                    Text(item.date.formatted(Date.FormatStyle.dateTime.month(.abbreviated).inBahrain))
                        .benahFont(.labelS)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(item.module.homeText)
                .frame(width: 44, height: 44)
                .background(item.module.homeTint, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(item.detail)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Space.s8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens \(item.module.displayName)")
    }
}

// MARK: - Row under "See all"

struct ActivityRow: View {
    let activity: HomeActivity
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Badge under the text (not beside it), so the name never gets squeezed.
            HStack(spacing: Space.s12) {
                ModuleIconTile(module: activity.module)

                VStack(alignment: .leading, spacing: Space.s4) {
                    HStack(spacing: 6) {
                        Text(activity.title)
                            .foregroundStyle(Color.benah.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        MuteMark(groupId: activity.groupId, style: .bodyMStrong, color: activity.module.muteMarkColor)
                    }
                    .benahFont(.bodyMStrong)
                    // Just the name. The section already says the status (In progress,
                    // Completed); only something waiting for me keeps its badge ("Pay now").
                    if activity.needsAction {
                        StatusBadge(activity.badge, tone: activity.badgeTone)
                            .fixedSize()
                            .padding(.top, 2)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

                BenahIconView(.chevron, size: 18)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(.vertical, Space.s12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(activity.badge), \(activity.subtitle)")
        .accessibilityHint("Opens \(activity.module.displayName)")
    }
}

// MARK: - Notification row

struct NotificationRow: View {
    let notification: AppNotification
    let detail: String
    /// Off while picking notifications to delete: tapping selects instead of opening.
    var showsChevron = true
    let onOpen: () -> Void

    /// The sender's initials. Only for notifications about a person.
    private var personInitials: String? { notification.personName(in: MemberNames.shared.names)?.initials }

    /// Icon used when the notification is not about a person.
    private var icon: BenahIcon {
        // A warning from the Benah team (Sarah, agreed with Fatima Alrafaei, 28 Dec).
        if isWarning { return .alert }
        switch notification.kind {
        case .voteOpen, .voteResults: return .vote
        case .paymentDue, .reminder: return .clock
        case .planConfirmed: return .calendar
        case .accountLimited: return .ban          // restricted: red, like the admin's choice
        case .accountRestored: return .shield
        case .general: return notification.module?.icon ?? .bell
        default: return notification.module?.icon ?? .bell
        }
    }

    var body: some View {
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

                if showsChevron {
                    BenahIconView(.chevron, size: 18)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            .benahCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(notification.isRead ? "" : "Unread")
    }

    private var isWarning: Bool { notification.title == "A warning from Benah" }
    private var isRestricted: Bool { notification.kind == .accountLimited }

    @ViewBuilder
    private var leading: some View {
        if let personInitials {
            AvatarView(initials: personInitials)
        } else {
            let module = notification.module
            BenahIconView(icon, size: 20)
                .foregroundStyle(isWarning ? Color.benah.warning : isRestricted ? Color.benah.danger
                                 : module?.color ?? Color.benah.brandNavy)
                .frame(width: 40, height: 40)
                .background(isWarning ? Color.benah.warningTint : isRestricted ? Color.benah.dangerTint
                            : module?.tint ?? Color.benah.brandNavyTint,
                            in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))
        }
    }
}

// MARK: - Segmented control

/// "All · Jam'iya · Qattah · Lammah". `nil` means All.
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

extension View {
    /// A name under its round picture: three lines and a little smaller before anything is cut.
    func nameUnderPicture() -> some View {
        multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.75)
    }
}
