// HomeSeeAllViews.swift
// The page behind "See all" beside Activity on Home: every group.
// It has the same filter as the Jam'iya and Qattah tabs.

import SwiftUI

// MARK: - Activity

enum ActivityFilter: String, FilterChoice {
    case all = "All", needsYou = "Needs you", inProgress = "In progress", completed = "Completed"
    var id: Self { self }

    /// Shown when nothing matches.
    var emptyText: String {
        switch self {
        case .all: "Nothing here yet"
        case .needsYou: "Nothing for you to do"
        case .inProgress: "Nothing in progress"
        case .completed: "Nothing completed"
        }
    }

    /// `part`: the heading the rows are under (.needsYou, .inProgress or .completed).
    func shows(_ part: ActivityFilter) -> Bool { self == .all || self == part }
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
            .map { part, rows in SeeAllSection(title: part.rawValue, rows: filter.shows(part) ? rows : []) }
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

// MARK: - The page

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
