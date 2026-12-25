// LammahSupport.swift
// Small helpers and shared pieces for the Lammah screens:
//   • how a Lammah is grouped on the Lammah tab, and its text for cards
//   • how a day's times are written ("Maghrib – Isha · 6:00 – 11:00 pm")
//   • LammahCalendar: the month grid used to pick days (Figma Create-PickDates,
//     AvailabilityCalendar, PlaceFirst-VenueSlots)
//   • DayTimesSheet: pick the parts of one day (Figma TimeRangeForADay)
//   • DayTimesList: the list of picked days under the calendar, each with an edit button
//
// Every day is worked out in Bahrain time (BenahTime), like the Jam'iya screens.

import SwiftUI

// MARK: - Grouping on the Lammah tab

enum LammahListGroup { case invitation, planning, upcoming, completed }

extension Lammah {
    func isHost(_ userId: String?) -> Bool { userId == hostId }

    func listGroup(for uid: String?) -> LammahListGroup {
        if let uid, invitedIds.contains(uid) { return .invitation }
        switch stage {
        case .collectingAvailability, .dateVote, .venueVote: return .planning
        // Still planning until the host confirms everything; then "upcoming" until it is over.
        case .confirmed, .completed: return isOver ? .completed : (isFinalised || stage == .completed ? .upcoming : .planning)
        }
    }

    /// People who have accepted (the host included).
    var memberCount: Int { participantIds.count - invitedIds.count }

    /// "13 – 19 Dec" from the first to the last candidate day, or nil when there are none.
    var dateRangeText: String? {
        guard let first = candidateDates.min(), let last = candidateDates.max() else { return nil }
        let day = Date.FormatStyle.dateTime.day().inBahrain
        let dayMonth = Date.FormatStyle.dateTime.day().month(.abbreviated).inBahrain
        if BenahTime.calendar.isDate(first, inSameDayAs: last) { return first.formatted(dayMonth) }
        let sameMonth = BenahTime.calendar.isDate(first, equalTo: last, toGranularity: .month)
        return "\(first.formatted(sameMonth ? day : dayMonth)) – \(last.formatted(dayMonth))"
    }

    /// Badge on the card, e.g. "Picking days".
    var stageText: String {
        switch stage {
        case .collectingAvailability: "Picking days"
        case .dateVote: "Date vote"
        case .venueVote: "Choosing place"
        case .confirmed, .completed: isOver ? "Completed" : (isFinalised ? "Fully confirmed" : "Confirming")
        }
    }

    var stageTone: BadgeTone {
        switch stage {
        case .collectingAvailability, .dateVote, .venueVote: .lammah
        case .confirmed, .completed: .success
        }
    }
}

// MARK: - Writing times

extension DayPart {
    /// "6:00 pm" style, for the start or end hour.
    static func clock(_ hour: Int) -> String {
        let h = hour % 12 == 0 ? 12 : hour % 12
        return "\(h):00"
    }

    static func suffix(_ hour: Int) -> String { hour < 12 || hour == 24 ? "am" : "pm" }

    /// "6:00 – 11:00 pm", or "8:00 am – 3:00 pm" when it crosses noon.
    static func range(from start: Int, to end: Int) -> String {
        suffix(start) == suffix(end)
            ? "\(clock(start)) – \(clock(end)) \(suffix(end))"
            : "\(clock(start)) \(suffix(start)) – \(clock(end)) \(suffix(end))"
    }

    /// "Maghrib 6 – 8 pm"
    var hint: String {
        let s = startHour % 12 == 0 ? 12 : startHour % 12
        let e = endHour % 12 == 0 ? 12 : endHour % 12
        return DayPart.suffix(startHour) == DayPart.suffix(endHour)
            ? "\(name) \(s) – \(e) \(DayPart.suffix(endHour))"
            : "\(name) \(s) \(DayPart.suffix(startHour)) – \(e) \(DayPart.suffix(endHour))"
    }
}

extension Array where Element == DayPart {
    /// The parts in order, grouped into runs that follow on (Maghrib + Isha = one run).
    private var runs: [[DayPart]] {
        var result: [[DayPart]] = []
        for part in Set(self).sorted() {
            if let last = result.last?.last, last.endHour == part.startHour {
                result[result.count - 1].append(part)
            } else {
                result.append([part])
            }
        }
        return result
    }

    /// "Maghrib – Isha · 6:00 – 11:00 pm".
    var summary: String {
        guard isTimeSet else { return "No time set" }
        let names = runs.map { run in
            run.count == 1 ? run[0].name : "\(run[0].name) – \(run[run.count - 1].name)"
        }
        let times = runs.map { DayPart.range(from: $0[0].startHour, to: $0[$0.count - 1].endHour) }
        return "\(names.joined(separator: ", ")) · \(times.joined(separator: ", "))"
    }
}

extension Date {
    /// "Fri 11 Dec"
    var lammahShortDay: String {
        formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).inBahrain)
    }

    /// "Friday 11 December"
    var lammahLongDay: String {
        formatted(Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).inBahrain)
    }
}

// MARK: - Icon tile

struct LammahIconTile: View {
    var icon: BenahIcon = .lammah
    var size: CGFloat = 44

    var body: some View {
        BenahIconView(icon, size: size * 0.5)
            .foregroundStyle(Color.benah.lammah)
            .frame(width: size, height: size)
            .background(Color.benah.lammahTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - "None of these days work"

/// A select box under the calendar for someone who can't make any of the offered days.
/// Ticking it doesn't send anything: the main button at the bottom does.
struct LammahNoneWorkBox: View {
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: Space.s8) {
                // Drawn by the shared checkbox; the whole row is what's tapped.
                CheckboxView(isChecked: $isOn)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Text("None of these days work for me")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.s8)
            .padding(.vertical, Space.s4)
            .background(isOn ? Color.benah.lammahTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - How the cost is shared

/// "How should it be split?": two cards side by side, each saying what it means,
/// so the choice can be made at a glance with one tap.
struct LammahSplitPicker: View {
    @Binding var split: VenueCost.Split

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("How should it be split?")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: Space.s12) {
                option(.equal, icon: .users, title: "Equal", text: "Everyone pays the same")
                option(.weighted, icon: .child, title: "Weighted", text: "Children under 12 pay half")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func option(_ value: VenueCost.Split, icon: BenahIcon, title: String, text: String) -> some View {
        let isSelected = split == value
        return Button { split = value } label: {
            VStack(alignment: .leading, spacing: Space.s8) {
                HStack {
                    BenahIconView(icon, size: 20).foregroundStyle(Color.benah.lammah)
                    Spacer()
                    RadioView(isSelected: isSelected)
                }
                Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text(text)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(isSelected ? Color.benah.lammahTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.benah.lammahSolid : Color.benah.borderDefault,
                                  lineWidth: isSelected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Calendar

/// A month of days to tap. The screen decides which days can be tapped, which are picked
/// and what happens on a tap, so the same grid works for every Lammah calendar.
struct LammahCalendar: View {
    /// Any day in the month being shown.
    @Binding var month: Date
    /// Show the "All" column of checkboxes that pick a whole week.
    var showsWeekBoxes: Bool = false
    let isEnabled: (Date) -> Bool
    let isSelected: (Date) -> Bool
    let onTap: (Date) -> Void
    /// Called with every tappable day of the week and whether it should now be picked.
    var onToggleWeek: ([Date], Bool) -> Void = { _, _ in }
    var selectedLegend: String = "Selected"
    var availableLegend: String = "Available"

    private var calendar: Calendar { BenahTime.calendar }

    private var firstOfMonth: Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month
    }

    private var firstOfThisMonth: Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: BenahTime.today)) ?? BenahTime.today
    }

    private var canGoBack: Bool { firstOfMonth > firstOfThisMonth }
    private var canGoForward: Bool {
        guard let limit = calendar.date(byAdding: .month, value: LammahRules.monthsAhead, to: firstOfThisMonth) else { return false }
        return firstOfMonth < limit
    }

    /// Weeks of the month, Sunday first; nil fills the spaces before the 1st and after the last day.
    private var weeks: [[Date?]] {
        guard let range = calendar.range(of: .day, in: .month, for: firstOfMonth) else { return [] }
        let leading = calendar.component(.weekday, from: firstOfMonth) - 1 // Sunday = 1
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for day in range {
            cells.append(calendar.date(byAdding: .day, value: day - 1, to: firstOfMonth))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    private let weekdayLetters = ["S", "M", "T", "W", "T", "F", "S"]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            header
            HStack(spacing: 4) {
                if showsWeekBoxes {
                    Text("All").frame(width: 32)
                }
                ForEach(0..<7, id: \.self) { index in
                    Text(weekdayLetters[index]).frame(maxWidth: .infinity)
                }
            }
            .benahFont(.caption)
            .foregroundStyle(Color.benah.textSecondary)
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 4) {
                        if showsWeekBoxes { weekBox(week) }
                        ForEach(0..<7, id: \.self) { index in
                            if let day = week[index] { cell(day) } else { Color.clear.frame(maxWidth: .infinity, minHeight: 44) }
                        }
                    }
                }
            }
            legend
        }
        .padding(Space.s16)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private var header: some View {
        HStack {
            Text(firstOfMonth.formatted(Date.FormatStyle.dateTime.month(.wide).year().inBahrain))
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            Spacer()
            monthButton(.back, enabled: canGoBack, label: "Previous month", by: -1)
            monthButton(.chevron, enabled: canGoForward, label: "Next month", by: 1)
        }
    }

    private func monthButton(_ icon: BenahIcon, enabled: Bool, label: String, by step: Int) -> some View {
        Button {
            if let next = calendar.date(byAdding: .month, value: step, to: firstOfMonth) { month = next }
        } label: {
            BenahIconView(icon, size: 14)
                .foregroundStyle(enabled ? Color.benah.textPrimary : Color.benah.textTertiary)
                .frame(width: 36, height: 36)
                .background(Color.benah.bgSunken, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func weekBox(_ week: [Date?]) -> some View {
        let days = week.compactMap { $0 }.filter(isEnabled)
        let allPicked = !days.isEmpty && days.allSatisfy(isSelected)
        return CheckboxView(isChecked: Binding(get: { allPicked }, set: { onToggleWeek(days, $0) }))
            .frame(width: 32, height: 44)
            .disabled(days.isEmpty)
            .opacity(days.isEmpty ? 0.4 : 1)
            .accessibilityLabel("Whole week")
    }

    private func cell(_ day: Date) -> some View {
        let enabled = isEnabled(day)
        let selected = isSelected(day)
        return Button { onTap(day) } label: {
            Text("\(calendar.component(.day, from: day))")
                .benahFont(.bodyMStrong)
            .foregroundStyle(selected ? Color.benah.textOnBrand
                             : (enabled ? Color.benah.textPrimary : Color.benah.textTertiary))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.benah.lammahSolid)
                } else if enabled {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.benah.bgSunken)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(day.lammahLongDay)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var legend: some View {
        HStack(spacing: Space.s16) {
            legendItem(Color.benah.lammahSolid, selectedLegend)
            legendItem(Color.benah.bgSunken, availableLegend)
            if showsWeekBoxes { legendItem(Color.benah.brandNavySolid, "Whole week") }
        }
        .accessibilityHidden(true)
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(text).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
        }
    }
}

// MARK: - Times for one day

/// Bottom sheet: add a time to a day, if you want to (Figma TimeRangeForADay). Picking nothing
/// leaves the day as it was: no time, or the times that were offered.
struct DayTimesSheet: View {
    let day: Date
    let initial: [DayPart]
    /// The parts of this day that can be picked. Anything else is not shown at all
    /// (a day offered only at Asr never lists Isha).
    var allowed: [DayPart] = DayPart.allCases
    let onSave: ([DayPart]) -> Void
    let onRemove: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var parts: Set<DayPart> = []
    /// The time was picked from the lower row (Morning or Night), not the prayer times.
    @State private var isGeneral = false

    private var allowedSet: Set<DayPart> { Set(allowed) }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add a time (optional)")
                        .benahFont(.title2)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(day.lammahLongDay)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                Button { dismiss() } label: {
                    BenahIconView(.close, size: 16)
                        .foregroundStyle(Color.benah.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(Color.benah.bgSunken, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(parts.isEmpty ? noPickTitle : "Selected time")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                Text(parts.isEmpty ? noPickText : selectedText)
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.s12)
            .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .accessibilityElement(children: .combine)

            if !prayerParts.isEmpty {
                ChipFlow(spacing: Space.s8) {
                    ForEach(prayerParts, id: \.self) { part in
                        prayerChip(part)
                    }
                }
            }

            // Morning and Night sit on their own row, apart from the prayer times.
            if hasMorning || hasNight {
                if !prayerParts.isEmpty { orDivider }
                ChipFlow(spacing: Space.s8) {
                    if hasMorning { generalChip(DayPart.morning.name, parts: [.morning]) }
                    if hasNight { generalChip("Night", parts: nightParts) }
                }
            }

            Text(allowed.sorted().map(\.hint).joined(separator: " · "))
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)

            HStack(spacing: Space.s12) {
                Button("Remove day") {
                    onRemove()
                    dismiss()
                }
                .buttonStyle(.benah(.destructive))
                Button("Save") {
                    // Nothing picked = no change to what was offered.
                    onSave((parts.isEmpty ? allowedSet : parts).sorted())
                    dismiss()
                }
                .buttonStyle(.benah(.primary))
            }
        }
        .padding(Space.s20)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            // Only a time that was actually chosen starts selected.
            let chosen = Set(initial).intersection(allowedSet)
            parts = chosen == allowedSet ? [] : chosen
            isGeneral = parts == [.morning] || parts == nightParts
        }
    }

    private var prayerParts: [DayPart] { allowed.filter { $0 != .morning }.sorted() }
    private var hasMorning: Bool { allowedSet.contains(.morning) }
    /// Night is Maghrib and Isha together, so it is only offered when both are.
    private var nightParts: Set<DayPart> { [.maghrib, .isha] }
    private var hasNight: Bool { nightParts.isSubset(of: allowedSet) }

    // The two rows never mix: picking from one clears the other.

    /// Prayer times can be combined with each other.
    private func prayerChip(_ part: DayPart) -> some View {
        BenahChip(part.name, isSelected: !isGeneral && parts.contains(part)) {
            if isGeneral {
                parts = []
                isGeneral = false
            }
            if parts.contains(part) {
                parts.remove(part)
            } else {
                parts.insert(part)
            }
            return
        }
    }

    /// Morning or Night: one at a time.
    private func generalChip(_ title: String, parts chipParts: Set<DayPart>) -> some View {
        let isOn = isGeneral && parts == chipParts
        return BenahChip(title, isSelected: isOn) {
            parts = isOn ? [] : chipParts
            isGeneral = !isOn
            return
        }
    }

    private var orDivider: some View {
        HStack(spacing: Space.s8) {
            Rectangle().fill(Color.benah.borderDefault).frame(height: 1)
            Text("or")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            Rectangle().fill(Color.benah.borderDefault).frame(height: 1)
        }
        .accessibilityHidden(true)
    }

    /// Some times were offered for this day (so picking nothing keeps those).
    private var hasOfferedTimes: Bool { allowed.isTimeSet }
    private var noPickTitle: String { hasOfferedTimes ? "Offered time" : "Time" }
    private var noPickText: String { hasOfferedTimes ? allowed.summary : "No time set" }

    /// "Maghrib + Isha · 6:00 – 11:00 pm"
    private var selectedText: String {
        let sorted = Array(parts).sorted()
        if parts == Set(DayPart.allCases) { return "Any time" }
        let times = sorted.summary.components(separatedBy: " · ").last ?? ""
        if isGeneral && parts == nightParts { return "Night · \(times)" }
        return "\(sorted.map(\.name).joined(separator: " + ")) · \(times)"
    }
}

/// Lays chips out in rows, moving to the next row when one is full.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - List of picked days

/// "Fri 11 Dec · Maghrib – Isha · 6:00 – 11:00 pm  ✎" rows in a card. A day without a time
/// gets an "Add time" button.
struct DayTimesList: View {
    let items: [DayTimes]
    /// false = nothing to choose on that day (only one time was offered), so no pencil.
    var canEdit: (DayTimes) -> Bool = { _ in true }
    let onEdit: (DayTimes) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.day) { index, item in
                HStack(spacing: Space.s12) {
                    LammahIconTile(icon: .clock, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.day.lammahShortDay)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        if item.parts.isTimeSet {
                            Text(item.parts.summary)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                    Spacer(minLength: Space.s8)
                    if canEdit(item) && !item.parts.isTimeSet {
                        Button("Add time") { onEdit(item) }
                            .buttonStyle(.benah(.secondary, size: .small))
                            .accessibilityLabel("Add a time for \(item.day.lammahLongDay), optional")
                    } else if canEdit(item) {
                        Button { onEdit(item) } label: {
                            BenahIconView(.edit, size: 16)
                                .foregroundStyle(Color.benah.textPrimary)
                                .frame(width: 40, height: 40)
                                .background(Color.benah.bgSunken, in: Circle())
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Change times for \(item.day.lammahLongDay)")
                    }
                }
                .padding(.vertical, Space.s12)
                .overlay(alignment: .bottom) { if index < items.count - 1 { Divider() } }
            }
        }
        .padding(.horizontal, Space.s16)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
}
