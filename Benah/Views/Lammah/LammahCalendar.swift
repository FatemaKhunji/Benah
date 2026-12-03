// LammahCalendar.swift
// The month calendar used on every "pick days" screen (Create-PickDates,
// AvailabilityCalendar, PlaceFirst-VenueSlots, Invitation-PickYourFreeDays…),
// and the sheet for choosing the parts of a day (TimeRangeForADay).
//
// 📘 Learning note
// The calendar doesn't know what a "selected" day means on each screen. The screen
// tells it how to draw each day (`style`) and what to do when one is tapped
// (`onTap`). That way one calendar works for organisers, members and places.

import SwiftUI

struct LammahCalendar: View {
    enum CellStyle: Equatable {
        /// Can't be picked: plain grey number.
        case plain
        /// Can be picked: grey rounded cell with a bold number.
        case available
        /// Picked: red cell, optionally with a small caption ("6–11pm").
        case selected(caption: String?)
    }

    struct LegendItem: Identifiable {
        enum Swatch { case selected, available, week }
        let swatch: Swatch
        let label: String
        var id: String { label }
    }

    let months: [Date]
    var showsWeekColumn = false
    let style: (DayKey) -> CellStyle
    let onTap: (DayKey) -> Void
    var onWeek: (([DayKey]) -> Void)? = nil
    var legend: [LegendItem] = []

    @State private var shownMonth: Date

    init(months: [Date], showsWeekColumn: Bool = false,
         legend: [LegendItem] = [],
         style: @escaping (DayKey) -> CellStyle,
         onTap: @escaping (DayKey) -> Void,
         onWeek: (([DayKey]) -> Void)? = nil) {
        let cleaned = months.isEmpty ? [LammahDay.startOfMonth(.now)] : months
        self.months = cleaned
        self.showsWeekColumn = showsWeekColumn
        self.legend = legend
        self.style = style
        self.onTap = onTap
        self.onWeek = onWeek
        _shownMonth = State(initialValue: cleaned[0])
    }

    private var monthIndex: Int {
        months.firstIndex { LammahDay.key($0) == LammahDay.key(shownMonth) } ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            header
            weekdayRow
            VStack(spacing: 6) {
                ForEach(Array(LammahDay.weeks(of: shownMonth).enumerated()), id: \.offset) { _, week in
                    weekRow(week)
                }
            }
            if !legend.isEmpty { legendRow }
        }
        .padding(Space.s16)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .elevation(.card)
    }

    private var header: some View {
        HStack {
            Text(LammahDay.month(shownMonth))
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            Spacer()
            monthButton(.back, enabled: monthIndex > 0, label: "Previous month") {
                shownMonth = months[monthIndex - 1]
            }
            monthButton(.chevron, enabled: monthIndex < months.count - 1, label: "Next month") {
                shownMonth = months[monthIndex + 1]
            }
        }
    }

    private func monthButton(_ icon: BenahIcon, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BenahIconView(icon, size: 16)
                .foregroundStyle(enabled ? Color.benah.textPrimary : Color.benah.textTertiary.opacity(0.5))
                .frame(width: 40, height: 40)
                .background(Color.benah.bgSunken, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var weekdayRow: some View {
        HStack(spacing: 4) {
            if showsWeekColumn {
                Text("All").benahFont(.captionStrong).foregroundStyle(Color.benah.textSecondary)
                    .frame(width: 32)
            }
            ForEach(Array(["S", "M", "T", "W", "T", "F", "S"].enumerated()), id: \.offset) { _, letter in
                Text(letter)
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func weekRow(_ week: [DayKey?]) -> some View {
        let pickable = week.compactMap { $0 }.filter { style($0) != .plain }
        let allPicked = !pickable.isEmpty && pickable.allSatisfy {
            if case .selected = style($0) { return true }
            return false
        }
        return HStack(spacing: 4) {
            if showsWeekColumn {
                Group {
                    if pickable.isEmpty {
                        Color.clear
                    } else {
                        Button { onWeek?(pickable) } label: {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(allPicked ? Color.benah.brandNavy : Color.benah.bgSurface)
                                .overlay {
                                    if allPicked {
                                        BenahIconView(.check, size: 14).foregroundStyle(Color.benah.textOnBrand)
                                    } else {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(Color.benah.borderStrong, lineWidth: 1.5)
                                    }
                                }
                                .frame(width: 24, height: 24)
                                .frame(width: 32, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Whole week")
                        .accessibilityValue(allPicked ? "Selected" : "Not selected")
                    }
                }
                .frame(width: 32, height: 44)
            }
            ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                if let day {
                    dayCell(day)
                } else {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 44)
                }
            }
        }
    }

    private func dayCell(_ day: DayKey) -> some View {
        let cellStyle = style(day)
        var caption: String? = nil
        var isSelected = false
        if case .selected(let c) = cellStyle {
            isSelected = true
            caption = c
        }
        let isAvailable = cellStyle == .available

        return Button { onTap(day) } label: {
            VStack(spacing: 0) {
                Text(LammahDay.dayNumber(day))
                    .font(.custom(isSelected || isAvailable ? "PlusJakartaSans-Bold" : "Inter-Medium",
                                  size: 15, relativeTo: .body))
                if let caption {
                    Text(caption)
                        .font(.custom("Inter-SemiBold", size: 9, relativeTo: .caption2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .foregroundStyle(isSelected ? Color.benah.textOnBrand
                             : isAvailable ? Color.benah.textPrimary : Color.benah.textTertiary)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.benah.lammahSolid)
                } else if isAvailable {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.benah.bgSunken)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(LammahDay.long(day))
        .accessibilityValue(cellValue(isSelected: isSelected, isAvailable: isAvailable, caption: caption))
    }

    private func cellValue(isSelected: Bool, isAvailable: Bool, caption: String?) -> String {
        if isSelected {
            if let caption { return "Selected, \(caption)" }
            return "Selected"
        }
        return isAvailable ? "Available" : "Not available"
    }

    private var legendRow: some View {
        HStack(spacing: Space.s16) {
            ForEach(legend) { item in
                HStack(spacing: 6) {
                    switch item.swatch {
                    case .selected:
                        RoundedRectangle(cornerRadius: 3).fill(Color.benah.lammahSolid).frame(width: 12, height: 12)
                    case .available:
                        RoundedRectangle(cornerRadius: 3).fill(Color.benah.bgSunken).frame(width: 12, height: 12)
                    case .week:
                        RoundedRectangle(cornerRadius: 3).fill(Color.benah.brandNavy)
                            .overlay { BenahIconView(.check, size: 9).foregroundStyle(Color.benah.textOnBrand) }
                            .frame(width: 12, height: 12)
                    }
                    Text(item.label).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension LammahCalendar.LegendItem {
    static let pickLegend: [LammahCalendar.LegendItem] = [
        .init(swatch: .selected, label: "Selected"),
        .init(swatch: .available, label: "Available"),
        .init(swatch: .week, label: "Whole week"),
    ]
}

/// Months between two days (inclusive), for the calendar arrows.
func lammahMonths(from first: DayKey, to last: DayKey) -> [Date] {
    var months: [Date] = []
    var month = LammahDay.startOfMonth(LammahDay.date(min(first, last)))
    let end = LammahDay.startOfMonth(LammahDay.date(max(first, last)))
    while month <= end && months.count < 24 {
        months.append(month)
        month = LammahDay.addMonths(1, to: month)
    }
    return months
}

// MARK: - Parts of a day

/// "Friday 11 December": all day, or Morning / Dhuhr / Asr / Maghrib / Isha.
struct TimeRangeSheet: View {
    let day: DayKey
    let initialParts: [DayPart]
    var canRemove = true
    let onSave: ([DayPart]) -> Void
    let onRemove: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var allDay: Bool
    @State private var parts: Set<DayPart>

    init(day: DayKey, initialParts: [DayPart], canRemove: Bool = true,
         onSave: @escaping ([DayPart]) -> Void, onRemove: @escaping () -> Void) {
        self.day = day
        self.initialParts = initialParts
        self.canRemove = canRemove
        self.onSave = onSave
        self.onRemove = onRemove
        let isAll = initialParts.isEmpty || Set(initialParts).count == DayPart.allCases.count
        _allDay = State(initialValue: isAll)
        _parts = State(initialValue: isAll ? [] : Set(initialParts))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack {
                Text(LammahDay.sheetTitle(day)).benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                Button { dismiss() } label: {
                    BenahIconView(.close, size: 18)
                        .foregroundStyle(Color.benah.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Color.benah.bgSunken, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            Toggle(isOn: $allDay) {
                Text("All day").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
            }
            .toggleStyle(.benah)

            VStack(alignment: .leading, spacing: 4) {
                Text("Selected times").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                Text(allDay ? LammahTime.sheetSummary([]) : (parts.isEmpty ? "Pick at least one" : LammahTime.sheetSummary(parts)))
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))

            FlowLayout(spacing: Space.s8) {
                ForEach(DayPart.allCases) { part in
                    BenahChip(part.name, isSelected: allDay || parts.contains(part)) {
                        if allDay {
                            allDay = false
                            parts = Set(DayPart.allCases)
                        }
                        if parts.contains(part) { parts.remove(part) } else { parts.insert(part) }
                        if parts.count == DayPart.allCases.count {
                            allDay = true
                            parts = []
                        }
                    }
                }
            }

            Text("Morning 8 am – 12 pm · Dhuhr 12 – 3 pm · Asr 3 – 6 pm · Maghrib 6 – 8 pm · Isha 8 – 11 pm")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)

            HStack(spacing: Space.s12) {
                if canRemove {
                    Button("Remove day") {
                        onRemove()
                        dismiss()
                    }
                    .buttonStyle(.benah(.destructive))
                }
                Button("Save") {
                    onSave(allDay ? [] : parts.sorted())
                    dismiss()
                }
                .buttonStyle(.benah(.primary))
                .disabled(!allDay && parts.isEmpty)
            }
        }
        .padding(Space.s20)
        .presentationDetents([.height(520)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.xl)
        .onChange(of: allDay) { _, isAll in
            if isAll { parts = [] }
        }
    }
}

/// Lays out views left to right and wraps onto the next line when full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
