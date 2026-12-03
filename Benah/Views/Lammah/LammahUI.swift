// LammahUI.swift
// Small building blocks shared by the Lammah screens (from the Figma Lammah frames):
// the screen frame with its round back button, date badges, option cards, vote bars,
// info banners, people rows, the red "hero" card and the cost fields.

import SwiftUI
import UIKit
import Observation

// MARK: - Hiding the floating tab bar on inner screens

/// Inner screens (not the tab's first screen) hide the floating tab bar, as in Figma.
@Observable
@MainActor
final class TabBarChrome {
    var isHidden = false
}

// MARK: - Screen frame

enum LammahLeadingButton { case back, close, hidden }

/// The standard Lammah screen: round back/close button, centred title, scrolling
/// content and an optional action bar pinned to the bottom.
struct LammahScreen<Content: View, Bottom: View>: View {
    let title: String
    var leading: LammahLeadingButton = .back
    var trailingIcon: BenahIcon? = nil
    var trailingLabel: String = ""
    var trailingAction: (() -> Void)? = nil
    var onLeading: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @ViewBuilder let bottom: () -> Bottom

    @Environment(\.dismiss) private var dismiss
    @Environment(TabBarChrome.self) private var chrome: TabBarChrome?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                content()
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if Bottom.self != EmptyView.self {
                VStack(spacing: Space.s12) { bottom() }
                    .padding(.horizontal, Space.s20)
                    .padding(.top, Space.s16)
                    .padding(.bottom, Space.s8)
                    .frame(maxWidth: .infinity)
                    .background {
                        Color.benah.bgCanvas
                            .overlay(alignment: .top) { Divider() }
                            .ignoresSafeArea()
                    }
            }
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { chrome?.isHidden = true }
    }

    private func leadingTapped() {
        if let onLeading { onLeading() } else { dismiss() }
    }

    private var header: some View {
        ZStack {
            Text(title)
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 64)
                .accessibilityAddTraits(.isHeader)
            HStack {
                switch leading {
                case .back:
                    CircleIconButton(icon: .back, label: "Back") { leadingTapped() }
                case .close:
                    CircleIconButton(icon: .close, label: "Close") { leadingTapped() }
                case .hidden:
                    EmptyView()
                }
                Spacer()
                if let trailingIcon, let trailingAction {
                    CircleIconButton(icon: trailingIcon, label: trailingLabel, action: trailingAction)
                }
            }
        }
        .padding(.horizontal, Space.s12)
        .padding(.vertical, Space.s8)
        .background(Color.benah.bgCanvas.ignoresSafeArea(edges: .top))
    }
}

extension LammahScreen where Bottom == EmptyView {
    init(title: String, leading: LammahLeadingButton = .back,
         trailingIcon: BenahIcon? = nil, trailingLabel: String = "",
         trailingAction: (() -> Void)? = nil, onLeading: (() -> Void)? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, leading: leading, trailingIcon: trailingIcon, trailingLabel: trailingLabel,
                  trailingAction: trailingAction, onLeading: onLeading, content: content, bottom: { EmptyView() })
    }
}

struct CircleIconButton: View {
    let icon: BenahIcon
    var label: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            BenahIconView(icon, size: 20)
                .foregroundStyle(Color.benah.textPrimary)
                .frame(width: 44, height: 44)
                .background(Color.benah.bgSurface, in: Circle())
                .elevation(.card)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Big screen heading ("When could it happen?") with an optional line under it.
struct LammahHeading: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// "INVITATIONS", "PLANNING"…
struct OverlineLabel: View {
    let text: String
    var color: Color = Color.benah.textSecondary
    init(_ text: String, color: Color = Color.benah.textSecondary) {
        self.text = text
        self.color = color
    }
    var body: some View {
        Text(text).benahFont(.overline).foregroundStyle(color)
    }
}

// MARK: - Cards and rows

/// A white card holding rows separated by thin lines.
struct CardList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item)
                    .padding(.vertical, Space.s12)
                if index < items.count - 1 { Divider() }
            }
        }
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s4)
        .frame(maxWidth: .infinity)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .elevation(.card)
    }
}

/// Coloured rounded square with an icon (place pin, clock, calendar…).
struct IconTile: View {
    let icon: BenahIcon
    var tint: Color = Color.benah.lammahTint
    var color: Color = Color.benah.lammah
    var size: CGFloat = 40

    var body: some View {
        BenahIconView(icon, size: size * 0.5)
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct PersonRow<Trailing: View>: View {
    let initials: String
    let name: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: Space.s12) {
            AvatarView(initials: initials)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer(minLength: Space.s8)
            trailing()
        }
        .accessibilityElement(children: .combine)
    }
}

extension PersonRow where Trailing == EmptyView {
    init(initials: String, name: String, subtitle: String? = nil) {
        self.init(initials: initials, name: name, subtitle: subtitle, trailing: { EmptyView() })
    }
}

/// "Venue price ............ BHD 180.000"
struct KeyValueRow: View {
    let label: String
    let value: String
    var valueColor: Color = Color.benah.textPrimary

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            Spacer(minLength: Space.s12)
            Text(value).benahFont(.bodyMStrong).foregroundStyle(valueColor).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Info / warning / success box (e.g. "Your vote: Fri 11 Dec.").
struct InfoBanner: View {
    enum Tone { case info, warning, success, lammah }
    var title: String? = nil
    let text: String
    var tone: Tone = .info

    private var colors: (fg: Color, bg: Color, icon: BenahIcon) {
        let c = Color.benah
        switch tone {
        case .info: return (c.info, c.infoTint, .info)
        case .warning: return (c.warning, c.warningTint, .alert)
        case .success: return (c.success, c.successTint, .check)
        case .lammah: return (c.lammah, c.lammahTint, .info)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(colors.icon, size: 20).foregroundStyle(colors.fg)
            VStack(alignment: .leading, spacing: 2) {
                if let title {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(colors.fg)
                }
                Text(text)
                    .benahFont(.caption)
                    .foregroundStyle(title == nil ? Color.benah.textPrimary : Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s16)
        .background(colors.bg, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Dates and options

/// The little calendar square: "FRI / 11".
struct DateBadge: View {
    let day: DayKey
    var isSelected = false

    var body: some View {
        VStack(spacing: 0) {
            Text(LammahDay.weekday(day).uppercased())
                .font(.custom("Inter-SemiBold", size: 10, relativeTo: .caption2))
            Text(LammahDay.dayNumber(day))
                .font(.custom("PlusJakartaSans-Bold", size: 20, relativeTo: .title3))
        }
        .foregroundStyle(isSelected ? Color.benah.textOnBrand : Color.benah.lammah)
        .frame(width: 52, height: 52)
        .background(isSelected ? Color.benah.lammahSolid : Color.benah.lammahTint,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A selectable card: date badge, title, subtitle, and whatever goes under it.
struct OptionCard<Trailing: View, Footer: View>: View {
    let day: DayKey
    let title: String
    let subtitle: String
    var isSelected = false
    var highlightBadge = false
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                DateBadge(day: day, isSelected: highlightBadge || isSelected)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Text(subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.s8)
                trailing()
            }
            footer()
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? Color.benah.lammahTint : Color.benah.bgSurface,
                    in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .strokeBorder(isSelected ? Color.benah.lammah : Color.benah.borderDefault, lineWidth: isSelected ? 1.5 : 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension OptionCard where Footer == EmptyView {
    init(day: DayKey, title: String, subtitle: String, isSelected: Bool = false, highlightBadge: Bool = false,
         @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(day: day, title: title, subtitle: subtitle, isSelected: isSelected,
                  highlightBadge: highlightBadge, trailing: trailing, footer: { EmptyView() })
    }
}

/// Horizontal progress/vote bar.
struct VoteBar: View {
    let fraction: Double
    var color: Color = Color.benah.lammah

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.benah.bgSunken)
                Capsule().fill(color)
                    .frame(width: max(fraction > 0 ? 6 : 0, proxy.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// "👥 8 of 8 available"
struct AvailableLabel: View {
    let text: String
    var color: Color = Color.benah.success

    var body: some View {
        HStack(spacing: 6) {
            BenahIconView(.users, size: 16)
            Text(text).benahFont(.captionStrong)
        }
        .foregroundStyle(color)
    }
}

// MARK: - The red summary card

struct LammahHeroCard: View {
    let date: String
    let time: String
    let place: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            line(.calendar, date)
            line(.clock, time)
            if !place.isEmpty { line(.pin, place) }
        }
        .padding(Space.s20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.lammahSolid, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func line(_ icon: BenahIcon, _ text: String) -> some View {
        HStack(spacing: Space.s12) {
            BenahIconView(icon, size: 18)
            Text(text).benahFont(.bodyMStrong)
        }
        .foregroundStyle(Color.benah.textOnBrand)
    }
}

/// Three grey tiles: "8 Adults going · 4 Children · 0 Not going".
struct StatTiles: View {
    let items: [(value: String, label: String)]

    var body: some View {
        HStack(spacing: Space.s8) {
            ForEach(items.indices, id: \.self) { i in
                VStack(spacing: 2) {
                    Text(items[i].value).benahFont(.amountM).foregroundStyle(Color.benah.textPrimary)
                    Text(items[i].label).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s12)
                .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Form pieces

struct ToggleCard: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text(subtitle).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
        }
        .toggleStyle(.benah)
        .benahCard()
    }
}

/// Two-option switch, e.g. Equal | Weighted.
struct TwoWayPicker: View {
    let left: String
    let right: String
    @Binding var isRight: Bool

    var body: some View {
        HStack(spacing: 4) {
            segment(left, selected: !isRight) { isRight = false }
            segment(right, selected: isRight) { isRight = true }
        }
        .padding(4)
        .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    private func segment(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .benahFont(.labelM)
                .foregroundStyle(selected ? Color.benah.textPrimary : Color.benah.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(selected ? Color.benah.bgSurface : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "−  2  +" (number of children).
struct CountStepper: View {
    @Binding var value: Int
    var range: ClosedRange<Int> = 0...12

    var body: some View {
        HStack {
            stepButton(.minus, enabled: value > range.lowerBound) { value -= 1 }
            Spacer()
            Text("\(value)").benahFont(.amountM).foregroundStyle(Color.benah.textPrimary)
            Spacer()
            stepButton(.plus, enabled: value < range.upperBound) { value += 1 }
        }
        .padding(4)
        .background(Color.benah.bgSunken, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Children")
        .accessibilityValue("\(value)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if value < range.upperBound { value += 1 }
            case .decrement: if value > range.lowerBound { value -= 1 }
            @unknown default: break
            }
        }
    }

    private func stepButton(_ icon: BenahIcon, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BenahIconView(icon, size: 18)
                .foregroundStyle(enabled ? Color.benah.textPrimary : Color.benah.textTertiary)
                .frame(width: 40, height: 40)
                .background(enabled ? Color.benah.bgSurface : Color.clear, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// A row with a radio circle, e.g. "Going" / "Not going".
struct RadioRow: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                RadioView(isSelected: isSelected)
                Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Spacer()
            }
            .padding(.vertical, Space.s8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Text field for an amount in BHD.
struct MoneyField: View {
    let label: String
    @Binding var text: String
    var isRequired = false
    var helper: String? = nil
    var error: String? = nil

    var body: some View {
        BenahTextField(label: label, text: $text, placeholder: "0.000", prefix: "BHD",
                       helper: helper, isRequired: isRequired, error: error, keyboard: .decimalPad)
    }
}

/// Text field look-alike that shows a date picker (Deposit deadline).
struct DateField: View {
    let label: String
    @Binding var date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
            HStack {
                Text(LammahDay.shortWithYear(date)).benahFont(.bodyL).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                DatePicker(label, selection: $date, displayedComponents: .date)
                    .labelsHidden()
                    .tint(Color.benah.brandNavy)
            }
            .padding(.leading, Space.s16)
            .padding(.trailing, Space.s8)
            .frame(height: 52)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(Color.benah.borderStrong, lineWidth: 1)
            }
        }
    }
}

/// Multi-line text field in the Benah style (Description).
struct BenahTextArea: View {
    let label: String
    @Binding var text: String
    var placeholder = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(2...5)
                .benahFont(.bodyL)
                .tint(Color.benah.brandNavy)
                .padding(.horizontal, Space.s16)
                .padding(.vertical, 14)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(Color.benah.borderStrong, lineWidth: 1)
                }
        }
    }
}

/// Text-style link button ("+ Add a place").
struct LinkButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).benahFont(.labelM).foregroundStyle(Color.benah.brandNavy)
        }
        .buttonStyle(.plain)
    }
}

/// Centred dialog card ("Date confirmed").
struct SuccessDialog: View {
    let title: String
    let message: String
    let action: () -> Void

    var body: some View {
        ZStack {
            Color.benah.backdrop.ignoresSafeArea()
            VStack(spacing: Space.s12) {
                IconTile(icon: .check, tint: Color.benah.successTint, color: Color.benah.success, size: 56)
                Text(title).benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
                Text(message)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.center)
                Button("Done", action: action)
                    .buttonStyle(.benah(.primary))
                    .padding(.top, Space.s8)
            }
            .padding(Space.s20)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
            .elevation(.sheet)
            .padding(.horizontal, Space.s32)
        }
        .accessibilityAddTraits(.isModal)
    }
}
