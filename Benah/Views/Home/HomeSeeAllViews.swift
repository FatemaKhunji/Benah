// HomeSeeAllViews.swift
// The pages behind "See all" on Home: every group (Activity) and every date (Coming up).
// Both have the same filter as the Jam'iya and Qattah tabs.

import SwiftUI

// MARK: - Activity

enum ActivityFilter: String, FilterChoice {
    case all = "All", jamiya = "Jam'iya", qattah = "Qattah", lammah = "Lammah"
    case needsYou = "Needs you", inProgress = "In progress", completed = "Completed"
    var id: Self { self }

    /// Shown when nothing matches.
    var emptyText: String {
        switch self {
        case .all: "Nothing here yet"
        case .jamiya: "No Jam'iyas"
        case .qattah: "No Qattahs"
        case .lammah: "No Lammahs"
        case .needsYou: "Nothing for you to do"
        case .inProgress: "Nothing in progress"
        case .completed: "Nothing completed"
        }
    }

    /// `part`: the heading the rows are under (.needsYou, .inProgress or .completed).
    func keeps(_ activity: HomeActivity, in part: ActivityFilter) -> Bool {
        switch self {
        case .all: true
        case .jamiya: activity.module == .jamiya
        case .qattah: activity.module == .qattah
        case .lammah: activity.module == .lammah
        case .needsYou, .inProgress, .completed: self == part
        }
    }
}

/// Every group: what needs me, the other running ones, then the finished ones.
struct AllActivitiesView: View {
    let viewModel: HomeViewModel
    /// An invitation is answered in the envelope sheet on Home.
    let onInvitation: () -> Void
    @State private var filter = ActivityFilter.all
    /// Opened on top of this page, so Back comes back to it with the same filter.
    @State private var openLink: GroupLink?

    var body: some View {
        let parts = [(ActivityFilter.needsYou, viewModel.needsYou), (.inProgress, viewModel.activities),
                     (.completed, viewModel.completed)]
            .map { part, rows in SeeAllSection(title: part.rawValue, rows: rows.filter { filter.keeps($0, in: part) }) }
        SeeAllPage(title: "Activity", sections: parts, filter: $filter, emptyText: filter.emptyText) { activity in
            ActivityRow(activity: activity) {
                if activity.isInvitation { onInvitation() }
                else { openLink = GroupLink(module: activity.module, id: activity.groupId) }
            }
        }
        .opensGroup($openLink, known: viewModel.jamiyas ?? [])
        // Home stops listening while this page covers it.
        .task { await viewModel.start() }
    }
}

// MARK: - Coming up

enum ComingUpFilter: String, FilterChoice {
    case all = "All", payments = "Payments", turn = "Your turn", firstRounds = "First rounds", lammah = "Lammah"
    var id: Self { self }

    var emptyText: String {
        switch self {
        case .all: "Nothing coming up"
        case .payments: "No payments coming up"
        case .turn: "No turn coming up"
        case .firstRounds: "No first rounds coming up"
        case .lammah: "No Lammahs coming up"
        }
    }

    func keeps(_ item: HomeComingUp) -> Bool {
        switch self {
        case .all: true
        case .payments: item.kind == .payment
        case .turn: item.kind == .turn
        case .firstRounds: item.kind == .firstRound
        case .lammah: item.kind == .outing
        }
    }
}

/// Every date ahead, soonest first, under its month.
struct AllComingUpView: View {
    let viewModel: HomeViewModel
    @State private var filter = ComingUpFilter.all
    /// Opened on top of this page, so Back comes back to it with the same filter.
    @State private var openLink: GroupLink?

    var body: some View {
        let months = HomeComingUp.byMonth(viewModel.allComingUp.filter(filter.keeps)).map { month, rows in
            SeeAllSection(title: month.formatted(Date.FormatStyle.dateTime.month(.wide).year().inBahrain), rows: rows)
        }
        SeeAllPage(title: "Coming up", sections: months, filter: $filter, emptyText: filter.emptyText) { item in
            ComingUpRow(item: item) { openLink = GroupLink(module: item.module, id: item.groupId) }
        }
        .opensGroup($openLink, known: viewModel.jamiyas ?? [])
        // Home stops listening while this page covers it.
        .task { await viewModel.start() }
    }
}

// MARK: - The page both use

private struct SeeAllSection<Row: Identifiable>: Identifiable {
    let title: String
    let rows: [Row]
    var id: String { title }
}

/// Headings with a card of rows each. The filter is beside the first heading, like in the Qattah tab.
private struct SeeAllPage<Row: Identifiable, Choice: FilterChoice, RowView: View>: View {
    let title: LocalizedStringKey
    let sections: [SeeAllSection<Row>]
    @Binding var filter: Choice
    let emptyText: String
    @ViewBuilder let row: (Row) -> RowView

    var body: some View {
        let shown = sections.filter { !$0.rows.isEmpty }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                if shown.isEmpty {
                    HStack {
                        Text(emptyText)
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                        Spacer()
                        FilterMenu(selection: $filter)
                    }
                }
                ForEach(shown) { section in
                    VStack(alignment: .leading, spacing: Space.s12) {
                        HStack {
                            SectionHeader(LocalizedStringKey(section.title))
                            if section.id == shown.first?.id { FilterMenu(selection: $filter) }
                        }
                        VStack(spacing: 0) {
                            ForEach(section.rows) { item in
                                if item.id != section.rows.first?.id { Divider().overlay(Color.benah.borderDefault) }
                                row(item)
                            }
                        }
                        .padding(.horizontal, Space.s16)
                        .padding(.vertical, Space.s4)
                        .benahCard(padding: 0)
                    }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}
