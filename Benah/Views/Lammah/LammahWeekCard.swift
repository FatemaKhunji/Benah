// LammahWeekCard.swift
// Task: L1 · Lammah list
//
// "This week" at the top of the Lammah tab: the seven days of the current week, a dot on
// the days with a confirmed Lammah, and the Lammahs of the day that is tapped (today at first).

import SwiftUI

struct LammahWeekCard: View {
    /// My confirmed Lammahs, of any week.
    let lammahs: [Lammah]
    /// The day tapped. nil = today.
    @Binding var selection: Date?
    let onOpen: (String) -> Void

    private var today: Date { BenahTime.today }
    private var week: [Date] { BenahTime.week(containing: today) }

    /// Back to today once the tapped day's week has passed.
    private var selectedDay: Date {
        guard let selection, week.contains(selection) else { return today }
        return selection
    }

    /// Earliest first. A Lammah with no time set goes last.
    private func items(on day: Date) -> [Lammah] {
        func start(_ lammah: Lammah) -> Int {
            guard let parts = lammah.confirmedParts, parts.isTimeSet else { return 24 }
            return parts.min()?.startHour ?? 24
        }
        return lammahs
            .filter { $0.confirmedDate.map(BenahTime.startOfDay) == day }
            .sorted { (start($0), $0.title) < (start($1), $1.title) }
    }

    var body: some View {
        let shown = items(on: selectedDay)
        VStack(alignment: .leading, spacing: Space.s12) {
            Text(selectedDay.formatted(Date.FormatStyle.dateTime.month(.wide).year().inBahrain))
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                ForEach(week, id: \.self) { day in dayButton(day) }
            }
            // The columns start a little outside the text, so "Sun" lines up with the title.
            .padding(.horizontal, -Space.s4)
            Divider()
                .padding(.bottom, -Space.s4) // the row below has its own height
            if shown.isEmpty {
                Text(selectedDay == today ? "No confirmed Lammahs today"
                                          : "No confirmed Lammahs on \(selectedDay.lammahShortDay)")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            } else {
                VStack(spacing: Space.s4) {
                    ForEach(shown) { lammah in
                        row(lammah)
                        if lammah.id != shown.last?.id { Divider() }
                    }
                }
            }
        }
        .padding([.horizontal, .top], Space.s16)
        .padding(.bottom, Space.s12)
        // No shadow, like the Lammah cards below it.
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = day == selectedDay
        let isToday = day == today
        let count = items(on: day).count
        return Button {
            withAnimation(.snappy(duration: 0.2)) { selection = day }
        } label: {
            VStack(spacing: 1) {
                Text(day.formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).inBahrain))
                    .benahFont(.labelS)
                    .foregroundStyle(isSelected ? Color.benah.textOnBrand : Color.benah.textSecondary)
                Text("\(BenahTime.calendar.component(.day, from: day))")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(isSelected ? Color.benah.textOnBrand
                                     : (isToday ? Color.benah.brandNavy : Color.benah.textPrimary))
                    .overlay(alignment: .bottom) {
                        if isToday {
                            LammahTodayUnderline(color: isSelected ? Color.benah.textOnBrand : Color.benah.brandNavy)
                                .offset(y: 1)
                        }
                    }
                Circle()
                    .fill(isSelected ? Color.benah.textOnBrand : Color.benah.lammah)
                    .frame(width: 4, height: 4)
                    .padding(.top, 2)
                    .opacity(count > 0 ? 1 : 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.vertical, 6)
            .frame(maxWidth: 46) // close to square, however wide the phone is
            .background(isSelected ? Color.benah.brandNavySolid : Color.clear,
                        in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            .frame(maxWidth: .infinity) // the whole column can be tapped
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isToday ? "Today, \(day.lammahLongDay)" : day.lammahLongDay)
        .accessibilityValue(count == 0 ? "No confirmed Lammahs"
                            : "\(count) confirmed \(count == 1 ? "Lammah" : "Lammahs")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func row(_ lammah: Lammah) -> some View {
        Button { onOpen(lammah.id) } label: {
            HStack(spacing: Space.s12) {
                LammahIconTile(icon: lammah.isOver ? .check : .calendar, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lammah.title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(detail(lammah))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.s8)
                BenahIconView(.chevron, size: 14)
                    .foregroundStyle(Color.benah.textTertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// "Family house · 8 adults · 4 children"
    private func detail(_ lammah: Lammah) -> String {
        let adults = lammah.attendingIds.count
        let children = lammah.childrenComing
        var parts: [String] = []
        if let venue = lammah.confirmedVenue { parts.append(venue.name) }
        parts.append("\(adults) \(adults == 1 ? "adult" : "adults")")
        if children > 0 { parts.append("\(children) \(children == 1 ? "child" : "children")") }
        return parts.joined(separator: " · ")
    }
}
