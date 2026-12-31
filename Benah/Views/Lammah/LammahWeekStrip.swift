// LammahWeekStrip.swift
// Task: L1 · Lammah list
//
// The top of the Lammah tab: the month and the seven days of the current week, one tile each,
// with a dot on the days that have a confirmed Lammah. The Lammahs of the chosen day are the
// first section of the timeline below (LammahHomeView).

import SwiftUI

extension Array where Element == Lammah {
    /// The ones on this day, earliest first. A Lammah with no time set goes last.
    func on(_ day: Date) -> [Lammah] {
        func start(_ lammah: Lammah) -> Int {
            guard let parts = lammah.confirmedParts, parts.isTimeSet else { return 24 }
            return parts.min()?.startHour ?? 24
        }
        return filter { $0.confirmedDate.map(BenahTime.startOfDay) == BenahTime.startOfDay(day) }
            .sorted { (start($0), $0.title) < (start($1), $1.title) }
    }
}

struct LammahWeekStrip<Trailing: View>: View {
    /// My confirmed Lammahs, of any week.
    let confirmed: [Lammah]
    let selectedDay: Date
    let onSelect: (Date) -> Void
    /// The button next to the month.
    @ViewBuilder let trailing: Trailing

    private var today: Date { BenahTime.today }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack {
                Text(selectedDay.formatted(Date.FormatStyle.dateTime.month(.wide).year().inBahrain))
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s8)
                trailing
            }
            .frame(minHeight: 36)
            HStack(spacing: 6) {
                ForEach(BenahTime.week(containing: today), id: \.self) { day in tile(day) }
            }
        }
    }

    private func tile(_ day: Date) -> some View {
        let isSelected = day == selectedDay
        let isToday = day == today
        let count = confirmed.on(day).count
        let shape = RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
        return Button {
            withAnimation(.snappy(duration: 0.2)) { onSelect(day) }
        } label: {
            VStack(spacing: 2) {
                Text(day.formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).inBahrain))
                    .benahFont(.labelS)
                    .foregroundStyle(isSelected ? Color.benah.lammah : Color.benah.textSecondary)
                Text("\(BenahTime.calendar.component(.day, from: day))")
                    .benahFont(.title3)
                    .foregroundStyle(isSelected ? Color.benah.lammah
                                     : (isToday ? Color.benah.brandNavy : Color.benah.textPrimary))
                    .overlay(alignment: .bottom) {
                        if isToday {
                            LammahTodayUnderline(color: isSelected ? Color.benah.lammah : Color.benah.brandNavy)
                                .offset(y: 1)
                        }
                    }
                Circle()
                    .fill(Color.benah.lammah)
                    .frame(width: 4, height: 4)
                    .padding(.top, 2)
                    .opacity(count > 0 ? 1 : 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.top, Space.s8)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Color.benah.lammahTint : Color.benah.bgSurface, in: shape)
            .overlay {
                shape.strokeBorder(isSelected ? Color.benah.lammahSolid : Color.benah.borderDefault,
                                   lineWidth: isSelected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isToday ? "Today, \(day.lammahLongDay)" : day.lammahLongDay)
        .accessibilityValue(count == 0 ? "No confirmed Lammahs"
                            : "\(count) confirmed \(count == 1 ? "Lammah" : "Lammahs")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
