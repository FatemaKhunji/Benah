// PaymentHistoryCharts.swift
// The two charts on Payment history: a donut of where the month's money went,
// and (later) bars for the last 6 months.
//
// 📘 Learning note: Swift Charts
// `Chart` draws marks from a list of items. `SectorMark` is one slice of a donut.
// Its size comes from the `angle` value, and `innerRadius` makes the hole.

import SwiftUI
import Charts

struct ModuleDonutChart: View {
    let shares: [ModuleShare]
    let total: Money

    var body: some View {
        VStack(spacing: Space.s12) {
            ZStack {
                if total.fils > 0 {
                    Chart(shares) { share in
                        SectorMark(angle: .value("Paid", share.total.fils),
                                   innerRadius: .ratio(0.62),
                                   angularInset: 2)
                            .foregroundStyle(share.module.color)
                            .cornerRadius(4)
                    }
                    .chartLegend(.hidden)
                } else {
                    Circle()
                        .stroke(Color.benah.borderStrong, lineWidth: 18)
                        .padding(9)
                }
                VStack(spacing: 2) {
                    Text("Paid")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                    Text(total.formatted())
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                }
            }
            .frame(height: 180)

            HStack(spacing: Space.s16) {
                ForEach(shares) { share in
                    HStack(alignment: .top, spacing: Space.s4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(share.module.color)
                            .frame(width: 10, height: 10)
                            .padding(.top, 3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(share.module.displayName)
                            Text(share.total.formatted())
                        }
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Split by module")
        .accessibilityValue(shares.map { "\($0.module.displayName) \($0.total.formatted())" }.joined(separator: ", "))
    }
}

// MARK: - Monthly bars
//
// MonthlyBarsChart.swift (lives in PaymentHistoryCharts.swift)
// Purpose: bar chart of what the user paid in each of the last months.
// The newest month is drawn lighter and labelled "so far" because it isn't finished.
//
// 📘 Learning note: a BarMark needs an x (the month name) and a y (the amount).
// We hide the y-axis numbers because the amounts are in fils and would look confusing.

struct MonthlyBarsChart: View {
    let months: [MonthTotal]   // oldest first, newest last

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Last 6 months (BHD)")
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.textSecondary)

            Chart(months) { month in
                BarMark(
                    x: .value("Month", label(for: month.monthStart)),
                    y: .value("Paid", month.total.fils)
                )
                .foregroundStyle(
                    isNewest(month)
                        ? Color.benah.brandNavy.opacity(0.4)
                        : Color.benah.brandNavy
                )
                .cornerRadius(4)
                .annotation(position: .top) {
                    VStack(spacing: 0) {
                        if isNewest(month) {
                            Text("so far")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        if month.total > .zero {
                            Text((Double(month.total.fils) / 1000)
                                .formatted(.number.precision(.fractionLength(0...3))))
                                .benahFont(.labelM)
                                .foregroundStyle(Color.benah.textPrimary)
                        }
                    }
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
            .frame(height: 160)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Payments in the last 6 months")
            .accessibilityValue(
                months
                    .map { "\(label(for: $0.monthStart)) \($0.total.formatted())" }
                    .joined(separator: ", ")
            )
        }
    }

    private func isNewest(_ month: MonthTotal) -> Bool {
        month.monthStart == months.last?.monthStart
    }

    // Short month name ("Dec"). BenahTime.calendar has no locale, so we set one on a copy.
    private func label(for date: Date) -> String {
        var calendar = BenahTime.calendar
        calendar.locale = Locale.current
        return calendar.shortMonthSymbols[calendar.component(.month, from: date) - 1]
    }
}
