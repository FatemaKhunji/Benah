// PaymentReportView.swift
//
// Purpose: the "Monthly report" screen opened from Payment history.
// Shows the last 6 months as bars, plus three numbers: total paid, monthly
// average and the busiest month. Read-only: it only uses the history it is given.
//
// 📘 Learning note: this screen receives the history from the screen before it
// instead of loading it again, so it opens instantly and needs no Firestore code.

import SwiftUI

struct PaymentReportView: View {
    let history: PaymentHistory

    private var months: [MonthTotal] {
        history.monthTotals(endingAt: .now, count: 6)
    }

    private var total: Money {
        months.reduce(Money.zero) { $0 + $1.total }
    }

    private var average: Money {
        Money(fils: total.fils / max(months.count, 1))
    }

    private var busiest: MonthTotal? {
        guard let top = months.max(by: { $0.total < $1.total }), top.total > .zero else { return nil }
        return top
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                MonthlyBarsChart(months: months)

                VStack(spacing: 0) {
                    statRow("Total paid", total.formatted())
                    Divider()
                    statRow("Average per month (6 months)", average.formatted())
                    Divider()
                    statRow("Most paid in", busiest.map { monthName($0.monthStart) } ?? "-")
                }
                .padding(Space.s16)
                .background(Color.benah.bgSurface,
                            in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            }
            .padding(Space.s16)
        }
        .benahScreenBackground()
        .navigationTitle("6-month report")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Payment report")
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            Spacer()
            Text(value)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
        }
        .padding(.vertical, Space.s12)
    }

    private func monthName(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = BenahTime.calendar
        formatter.timeZone = BenahTime.timeZone
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: date)
    }
}
