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
