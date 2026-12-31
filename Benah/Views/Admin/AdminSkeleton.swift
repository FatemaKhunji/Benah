// AdminSkeleton.swift
// Task X1 (Sarah Aljannusani): grey placeholder shapes while an admin screen loads, instead
// of a spinner, so the screen keeps its shape and the content appears in place.
//
// They're all made of SkeletonBlock, the same pulsing grey as the member screens (30 Dec,
// Sarah). Each one has the layout of what it stands in for (31 Dec).
//
// 📘 Learning note: a skeleton is only for "not loaded yet". Once the answer is in, an empty
// list and an error each show their own words, so a page never pulses forever.

import SwiftUI

/// One part of a page that loads by itself (Manage has two).
enum AdminLoad {
    case loading, loaded, failed
}

// MARK: - Rows of a list

struct AdminSkeletonRows: View {
    /// Which row it stands in for.
    enum Style {
        /// A report or a notification: icon, two lines, how long ago.
        case report
        /// A person: round picture, name, number, status.
        case person
        /// A group: icon, name, host, summary, status.
        case group
        /// A line in the action log: small icon, two lines, the time.
        case log
        /// Only text: a title and a line under it.
        case text
    }

    var count = 4
    var style: Style = .report
    /// Inside a card (Overview) the rows have more room than in a list.
    var padding: CGFloat = 4

    var body: some View {
        ForEach(0..<count, id: \.self) { _ in
            HStack(alignment: style == .person ? .center : .top, spacing: Space.s12) {
                switch style {
                case .report, .group: SkeletonBlock(width: 40, height: 40, cornerRadius: 10)
                case .person: SkeletonBlock(width: 40, height: 40, cornerRadius: 20)
                case .log: SkeletonBlock(width: 36, height: 36, cornerRadius: 10)
                case .text: EmptyView()
                }
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(width: 150, height: 14)
                    SkeletonBlock(width: 110, height: 11)
                    if style == .group { SkeletonBlock(width: 90, height: 11) }
                }
                .padding(.top, 2)
                Spacer(minLength: Space.s8)
                switch style {
                case .person, .group: SkeletonBlock(width: 60, height: 22, cornerRadius: 11)
                case .report, .log, .text: SkeletonBlock(width: 44, height: 11)
                }
            }
            .padding(.vertical, padding)
            .adminSkeletonLabel()
        }
    }
}

extension View {
    /// VoiceOver says "Loading" once instead of reading the grey shapes.
    func adminSkeletonLabel() -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel("Loading")
    }
}

// MARK: - Cards

/// Stands in for AdminControlCard: an icon, a title and a line under it.
struct AdminCardSkeleton: View {
    var body: some View {
        HStack(spacing: Space.s12) {
            SkeletonBlock(width: 44, height: 44, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 6) {
                SkeletonBlock(width: 140, height: 14)
                SkeletonBlock(width: 190, height: 11)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s12)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.benah.borderDefault, lineWidth: 1)
        }
        .adminSkeletonLabel()
    }
}

/// Stands in for "What's happening": a card with a timeline.
struct AdminTimelineSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(alignment: .top, spacing: Space.s12) {
                    SkeletonBlock(width: 14, height: 14, cornerRadius: 7)
                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBlock(width: 190, height: 14)
                        SkeletonBlock(width: 130, height: 11)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .benahCard()
        .adminSkeletonLabel()
    }
}

/// Stands in for "Last 5 weeks": the legend, then two bars for each week.
struct AdminChartSkeleton: View {
    private let bars: [(CGFloat, CGFloat)] = [(60, 90), (100, 50), (40, 70), (80, 110), (50, 80)]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                SkeletonBlock(width: 60, height: 11)
                SkeletonBlock(width: 90, height: 11)
            }
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(bars.indices, id: \.self) { i in
                    VStack(spacing: Space.s8) {
                        HStack(alignment: .bottom, spacing: 4) {
                            SkeletonBlock(width: 14, height: bars[i].0, cornerRadius: 4)
                            SkeletonBlock(width: 14, height: bars[i].1, cornerRadius: 4)
                        }
                        SkeletonBlock(width: 36, height: 10)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: 180)
        .adminSkeletonLabel()
    }
}

/// Stands in for the action log's strip of days.
struct AdminDaysSkeleton: View {
    var body: some View {
        HStack(spacing: Space.s8) {
            ForEach(0..<4, id: \.self) { _ in SkeletonBlock(width: 56, height: 64, cornerRadius: 14) }
            Spacer(minLength: 0)
            SkeletonBlock(width: 48, height: 64, cornerRadius: 14)
        }
        .adminSkeletonLabel()
    }
}

// MARK: - A report

/// Stands in for "The payment": who paid whom, then its details.
struct AdminPaymentSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            VStack(alignment: .leading, spacing: 6) {
                SkeletonBlock(width: 180, height: 14)
                SkeletonBlock(width: 130, height: 11)
            }
            ForEach(0..<3, id: \.self) { _ in
                HStack {
                    SkeletonBlock(width: 70, height: 12)
                    Spacer()
                    SkeletonBlock(width: 100, height: 12)
                }
            }
        }
        .padding(.vertical, 4)
        .adminSkeletonLabel()
    }
}

/// What a report's page shows under "You're handling this report" until its group and
/// members are here: the payment (if it's about one), then the choices.
struct AdminReportSkeleton: View {
    let hasPayment: Bool
    let isAppeal: Bool

    var body: some View {
        if hasPayment {
            Section("The payment") { AdminPaymentSkeleton() }
        }
        if isAppeal {
            Section("Their appeal") { AdminSkeletonRows(count: 1, style: .log) }
            Section {
                ForEach(0..<2, id: \.self) { _ in
                    SkeletonBlock(height: 52, cornerRadius: 16)
                        .adminCardRow()
                        .adminSkeletonLabel()
                }
            }
        } else {
            Section("What should happen?") {
                ForEach(0..<3, id: \.self) { _ in AdminCardSkeleton().adminCardRow() }
            }
        }
    }
}

// MARK: - A whole page

/// A group's review page before the group is loaded: its title, the review card and button,
/// and "What's happening".
struct AdminGroupPageSkeleton: View {
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Space.s8) {
                    SkeletonBlock(width: 100, height: 12)
                    SkeletonBlock(width: 200, height: 28)
                }
                .padding(.leading, 4)
                .adminSkeletonLabel()
                .adminListHeaderRow()
            }
            Section {
                AdminCardSkeleton().adminCardRow()
                SkeletonBlock(height: 52, cornerRadius: 16)
                    .adminCardRow()
                    .adminSkeletonLabel()
            }
            Section("What's happening") { AdminTimelineSkeleton().adminCardRow() }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .adminTabBarRoom()
    }
}

#Preview("Admin skeletons") {
    List {
        Section("Reports") { AdminSkeletonRows(count: 2) }
        Section("Accounts") { AdminSkeletonRows(count: 2, style: .person) }
        Section("Groups") { AdminSkeletonRows(count: 2, style: .group) }
        Section("Action log") {
            AdminDaysSkeleton()
            AdminSkeletonRows(count: 2, style: .log)
        }
        Section("Last 5 weeks") { AdminChartSkeleton() }
        AdminReportSkeleton(hasPayment: true, isAppeal: false)
    }
}
