// AdminCards.swift
// Sarah Aljannusani (28 Dec): pieces that keep the admin screens from looking like plain
// text: coloured buttons, tiles for a group's details, control cards, and a timeline.

import SwiftUI

// MARK: - A coloured button (like Benah's buttons, in another colour)

/// "Remind the host" in saffron, so it doesn't look like "Give it back".
struct AdminColorButtonStyle: ButtonStyle {
    let color: Color
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .benahFont(.button)
            .foregroundStyle(isEnabled ? color : Color.benah.textTertiary)
            .padding(.horizontal, Space.s24)
            .frame(height: 52)
            .frame(maxWidth: .infinity)
            .background(isEnabled ? tint : Color.benah.bgSunken,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(configuration.isPressed ? 0.08 : 0))
            }
    }
}

extension View {
    func adminColorButton(_ color: Color, tint: Color) -> some View {
        buttonStyle(AdminColorButtonStyle(color: color, tint: tint))
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }
}

// MARK: - Tiles for a group's details

/// "Monthly amount · BHD 50.000" as a small card, two side by side.
struct AdminInfoTile: View {
    let icon: BenahIcon
    let label: String
    let value: String
    var color: Color = Color.benah.brandNavy
    var tint: Color = Color.benah.brandNavyTint

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint)
                .frame(width: 36, height: 36)
                .overlay { BenahIconView(icon, size: 18).foregroundStyle(color) }
            Text(value)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(label)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .benahCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - A control as a card button

/// One group control: a coloured icon tile, the title, why or what it does, and a chevron.
/// Greyed out (with the reason) when it can't be used.
struct AdminControlCard: View {
    let title: String
    let detail: String
    let icon: BenahIcon
    let color: Color
    let tint: Color
    var isEnabled = true
    var isWorking = false
    /// Only when tapping opens another page. An action (it asks to confirm) has no arrow.
    var showsChevron = false

    var body: some View {
        HStack(spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isEnabled ? tint : Color.benah.bgSunken)
                .frame(width: 44, height: 44)
                .overlay { BenahIconView(icon, size: 20).foregroundStyle(isEnabled ? color : Color.benah.textTertiary) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(isEnabled ? Color.benah.textPrimary : Color.benah.textTertiary)
                Text(detail)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: Space.s8)
            if isWorking {
                ProgressView()
            } else if isEnabled, showsChevron {
                BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
            }
        }
        .padding(Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isEnabled ? color.opacity(0.25) : Color.benah.borderDefault, lineWidth: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// A card inside a List with no white row behind it.
    func adminCardRow() -> some View {
        listRowBackground(Color.clear)
            // A little room each side, so a card's border is never cut at the edges.
            .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
            .listRowSeparator(.hidden)
    }
}

// MARK: - A row with an icon (instead of "Label   value" text)

struct AdminIconRow: View {
    let icon: String
    let label: String
    let value: String
    var color: Color = Color.benah.brandNavy
    var tint: Color = Color.benah.brandNavyTint

    var body: some View {
        HStack(spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint)
                .frame(width: 36, height: 36)
                .overlay { Image(systemName: icon).foregroundStyle(color) }
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                Text(value)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Timeline

/// A dot, the line down to the next dot, and what happened. Used for a report's progress
/// (Sent → An admin is looking at it → Done) and for "What's happening" in a group.
struct TimelineRow<Content: View>: View {
    let isDone: Bool
    var isLast = false
    var color: Color = Color.benah.brandNavy
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            VStack(spacing: 0) {
                Circle()
                    .fill(isDone ? color : Color.benah.bgSurface)
                    .overlay { Circle().stroke(isDone ? color : Color.benah.borderStrong, lineWidth: 2) }
                    .frame(width: 14, height: 14)
                    .padding(.top, 3)
                if !isLast {
                    Rectangle()
                        .fill(isDone ? color.opacity(0.5) : Color.benah.borderDefault)
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 14)
            content
                .padding(.bottom, isLast ? 0 : Space.s16)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A small rounded label for a date or a state, like the bubbles in the sketch.
struct TimelineChip: View {
    let text: String
    var color: Color = Color.benah.brandNavy
    var tint: Color = Color.benah.brandNavyTint

    var body: some View {
        Text(text)
            .benahFont(.caption)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(tint, in: Capsule())
    }
}

/// Choose a day (29 Dec, Sarah): a strip of the days that have something on them, newest
/// first, each with how many, and a calendar for any other date. Used by the action log and
/// by Average time. With `allTitle`, the strip starts with a chip for every day ("All 30 days").
struct AdminDayPicker: View {
    /// The days that have something, newest first.
    let days: [Date]
    /// How many things on that day (shown under the date).
    let count: (Date) -> Int
    /// The chosen day; nil = every day (only when `allTitle` is given).
    @Binding var selection: Date?
    var allTitle: String? = nil

    @State private var showCalendar = false

    var body: some View {
        HStack(spacing: Space.s8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s8) {
                    if let allTitle { allChip(allTitle) }
                    ForEach(days, id: \.self) { dayChip($0) }
                }
                .padding(.vertical, 2)
            }
            Button { showCalendar = true } label: {
                Image(systemName: "calendar")
                    .font(.title3)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 48, height: 64)
                    .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pick a date")
        }
        .sheet(isPresented: $showCalendar) {
            NavigationStack {
                VStack {
                    DatePicker("Date",
                               selection: Binding(get: { selection ?? days.first ?? .now },
                                                  set: { selection = Calendar.current.startOfDay(for: $0) }),
                               in: (days.last ?? .now)...Date.now, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(Color.benah.brandNavy)
                        .padding()
                    Spacer()
                }
                .navigationTitle("Pick a date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { showCalendar = false } }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func chipLook<Content: View>(isOn: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(minWidth: 52, minHeight: 64)
            .padding(.horizontal, 2)
            .foregroundStyle(isOn ? Color.benah.textOnBrand : Color.benah.textPrimary)
            .background(isOn ? Color.benah.brandNavy : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.benah.borderDefault, lineWidth: isOn ? 0 : 1)
            }
    }

    private func allChip(_ title: String) -> some View {
        let isOn = selection == nil
        return Button { selection = nil } label: {
            chipLook(isOn: isOn) {
                VStack(spacing: 2) {
                    Image(systemName: "calendar.badge.clock").font(.callout)
                    Text(title).benahFont(.caption).multilineTextAlignment(.center)
                }
                .padding(.horizontal, Space.s8)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func dayChip(_ d: Date) -> some View {
        let isOn = selection.map { Calendar.current.isDate(d, inSameDayAs: $0) } ?? false
        let n = count(d)
        return Button { selection = d } label: {
            chipLook(isOn: isOn) {
                VStack(spacing: 2) {
                    Text(d.formatted(.dateTime.weekday(.abbreviated))).benahFont(.caption)
                    Text(d.formatted(.dateTime.day())).benahFont(.bodyMStrong)
                    Text("\(n)").benahFont(.caption).opacity(0.8)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(d.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(n)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The days that have something, newest first, from a list of dates.
    static func days(of dates: [Date]) -> [Date] {
        Array(Set(dates.map { Calendar.current.startOfDay(for: $0) })).sorted(by: >)
    }

    /// "Today", "Yesterday" or "Monday 28 Dec".
    static func title(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
}
