// MonthPickerSheet.swift
// A year-at-a-glance picker: arrows change the year, and 12 month buttons below.
// Months after the current month can't be picked.

import SwiftUI

struct MonthPickerSheet: View {
    let selectedMonth: Date
    let onSelect: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var year: Int

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.s12), count: 3)

    init(selectedMonth: Date, onSelect: @escaping (Date) -> Void) {
        self.selectedMonth = selectedMonth
        self.onSelect = onSelect
        _year = State(initialValue: BenahTime.calendar.component(.year, from: selectedMonth))
    }

    private var currentYear: Int {
        BenahTime.calendar.component(.year, from: .now)
    }

    var body: some View {
        VStack(spacing: Space.s20) {
            HStack {
                Button { year -= 1 } label: {
                    BenahIconView(.back, size: 18)
                }
                .foregroundStyle(Color.benah.brandNavy)
                .accessibilityLabel("Previous year")
                Spacer()
                Text(verbatim: String(year))
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer()
                Button { year += 1 } label: {
                    BenahIconView(.chevron, size: 18)
                }
                .foregroundStyle(year < currentYear ? Color.benah.brandNavy : Color.benah.textSecondary.opacity(0.4))
                .disabled(year >= currentYear)
                .accessibilityLabel("Next year")
            }
            .buttonStyle(.borderless)

            LazyVGrid(columns: columns, spacing: Space.s12) {
                ForEach(1...12, id: \.self) { month in
                    monthButton(month)
                }
            }
            Spacer()
        }
        .padding(Space.s20)
        .benahScreenBackground()
        .presentationDetents([.medium])
    }

    private func monthButton(_ month: Int) -> some View {
        let date = BenahTime.calendar.date(from: DateComponents(year: year, month: month, day: 1))!
        let isFuture = date > PaymentHistory.monthStart(of: .now)
        let isSelected = date == selectedMonth
        return Button {
            onSelect(date)
            dismiss()
        } label: {
            Text(monthName(month))
                .benahFont(.labelM)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(isSelected ? Color.benah.textOnBrand
                                            : (isFuture ? Color.benah.textSecondary.opacity(0.4) : Color.benah.textPrimary))
                .background(isSelected ? Color.benah.brandNavySolid : Color.benah.bgSurface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }
    
    /// "Jan", "Feb", … in the phone's language.
    private func monthName(_ month: Int) -> String {
        var calendar = BenahTime.calendar
        calendar.locale = Locale.current
        return calendar.shortMonthSymbols[month - 1]
    }
}
