// AdminAccountsView.swift
// Task X3 (Sarah Aljannusani): the Accounts tab.
//
//   All · Restricted · Admins, a search bar (name, number or email), one row per person
//   → their page (AdminPersonView): groups, reports about them, Restrict / Lift restriction.
//
// Admin accounts are created only in the Firebase console, never here.

import SwiftUI

struct AdminAccountsView: View {
    @Binding var filter: AccountFilter
    @Environment(AppSession.self) private var session
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @State private var model: AdminAccountsViewModel?
    @State private var search = ""
    @State private var searchY: CGFloat = .greatestFiniteMagnitude
    /// Admins tab: show only the deactivated admins (the filter button).
    @State private var onlyDeactivated = false
    /// The sort button beside the tabs (30 Dec, Sarah).
    @State private var sort: AccountSort = .name
    enum AccountSort: String, CaseIterable { case name = "Name A–Z", newest = "Newest joined", oldest = "Oldest joined" }
    /// Users tab: accounts deleted in the last 30 days (29 Dec, Sarah). The filter only shows
    /// when there are some.
    @State private var allDeleted: [DeletedAccount] = []
    /// Without the ones who signed up again: they're in the normal list (31 Dec).
    private var deleted: [DeletedAccount] {
        guard let model, !model.isLoading else { return [] }
        return AdminAccountsViewModel.stillDeleted(allDeleted, users: model.users)
    }
    @State private var onlyDeleted = false
    private var showsDeletedFilter: Bool { filter == .all && !deleted.isEmpty }

    /// Nothing could be loaded: the error says so, not "Nobody here yet" or "Users · 0".
    private var loadFailed: Bool { model?.error != nil && model?.users.isEmpty == true }
    private var showsCounts: Bool { model?.isLoading == false && !loadFailed }

    private var deactivatedCount: Int { model?.deactivated.count ?? 0 }
    /// The filter button: super admin, Admins tab, and someone is deactivated.
    private var showsDeactivatedFilter: Bool { isSuperAdmin && filter == .admins && deactivatedCount > 0 }
    private var listFilter: AccountFilter { showsDeactivatedFilter && onlyDeactivated ? .deactivated : filter }

    var body: some View {
        List {
            Section {
                AdminHeader(overline: "Everyone on Benah", title: "Accounts")
                    .adminListHeaderRow()
            }
            // One block, close together (like the action log).
            Section {
                AdminSearchRow(text: $search, prompt: "Name, number or email", suggestsNumbers: true, y: $searchY)
            }
            Section {
                Picker("Show", selection: $filter) {
                    ForEach(AccountFilter.tabs) { option in
                        Text(showsCounts ? "\(option.title) · \(model?.count(option) ?? 0)" : option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
                // Sort on the left; Deleted · N on the right when there are some (30 Dec, Sarah).
                HStack {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(AccountSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Label(sort.rawValue, systemImage: "arrow.up.arrow.down")
                            .benahFont(.labelM)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(Color.benah.brandNavy)
                            .background(Color.benah.brandNavyTint, in: Capsule())
                    }
                    Spacer()
                    if showsDeletedFilter {
                        Button { onlyDeleted.toggle() } label: {
                            Label("Deleted · \(deleted.count)",
                                  systemImage: onlyDeleted ? "line.3.horizontal.decrease.circle.fill"
                                                           : "line.3.horizontal.decrease.circle")
                                .benahFont(.labelM)
                                .foregroundStyle(onlyDeleted ? Color.benah.brandNavy : Color.benah.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(onlyDeleted ? .isSelected : [])
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: Space.s8, leading: 0, bottom: 0, trailing: 0))
                if showsDeactivatedFilter {
                    HStack {
                        Spacer()
                        Button { onlyDeactivated.toggle() } label: {
                            Label("Deactivated · \(deactivatedCount)",
                                  systemImage: onlyDeactivated ? "line.3.horizontal.decrease.circle.fill"
                                                               : "line.3.horizontal.decrease.circle")
                                .benahFont(.labelM)
                                .foregroundStyle(onlyDeactivated ? Color.benah.brandNavy : Color.benah.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(onlyDeactivated ? .isSelected : [])
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: Space.s8, leading: 0, bottom: 0, trailing: 0))
                }
            }

            if let error = model?.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }

            let people = (model?.shown(listFilter, search: search) ?? []).sorted {
                switch sort {
                case .name: $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending
                case .newest: $0.createdAt > $1.createdAt
                case .oldest: $0.createdAt < $1.createdAt
                }
            }
            if showsDeletedFilter && onlyDeleted {
                Section {
                    let shownDeleted = deleted.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
                    if shownDeleted.isEmpty {
                        Text("No one matches \"\(search)\".").foregroundStyle(Color.benah.textSecondary)
                    }
                    ForEach(shownDeleted) { gone in
                        HStack(spacing: Space.s12) {
                            AvatarView(initials: gone.name.initials).opacity(0.5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(gone.name)
                                    .benahFont(.bodyMStrong)
                                    .foregroundStyle(Color.benah.textSecondary)
                                Text("Deleted their account on \(gone.deletedAt.formatted(.dateTime.day().month(.abbreviated)))")
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textTertiary)
                            }
                            Spacer()
                            StatusBadge("Deleted", tone: .neutral)
                        }
                    }
                } footer: {
                    Text("Members delete their own account, only when nothing is running, they aren't restricted and nothing is being looked at. Only the name and date stay, for \(DeletedAccount.shownDays) days.")
                }
            } else {
            Section {
                if model?.isLoading ?? true {
                    AdminSkeletonRows(count: 6, style: .person)
                } else if loadFailed {
                    EmptyView()   // the error above says it
                } else if people.isEmpty {
                    Text(search.isEmpty ? "Nobody here yet." : "No one matches \"\(search)\".")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                } else {
                    ForEach(people) { person in
                        NavigationLink {
                            AdminPersonView(user: person) { saved in model?.replace(saved) }
                        } label: {
                            AdminPersonRow(user: person,
                                           isDeactivated: model?.deactivated.contains(person.id) ?? false)
                        }
                        // The same line under every row, from the left edge (it was cut short
                        // under some names).
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    }
                }
            }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminStickySearch(text: $search, prompt: "Name, number or email", suggestsNumbers: true, rowY: searchY)
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Accounts")
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            await model?.load(isSuperAdmin: isSuperAdmin)
            allDeleted = await session.adminService?.recentlyDeleted() ?? []
        }
        .task(id: isSuperAdmin) {
            // Runs again each time this screen comes back into view (e.g. after deleting a
            // group or restricting someone), so the list is never out of date.
            allDeleted = await session.adminService?.recentlyDeleted() ?? []
            if let model { await model.load(isSuperAdmin: isSuperAdmin); return }
            let model = AdminAccountsViewModel(store: session.store)
            self.model = model
            await model.load(isSuperAdmin: isSuperAdmin)
        }
    }
}

/// Initials, name, number and Active / Restricted / Admin.
struct AdminPersonRow: View {
    let user: AppUser
    var isDeactivated = false

    private var status: String { isDeactivated ? "Deactivated" : AdminAccountsViewModel.statusText(for: user) }
    private var tone: BadgeTone {
        switch status {
        case "Deactivated": .neutral
        case "Admin": .brand
        case "Restricted": .danger
        default: .success
        }
    }

    var body: some View {
        HStack(spacing: Space.s12) {
            AvatarView(initials: user.initials)
            VStack(alignment: .leading, spacing: 2) {
                Text(user.fullName)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .lineLimit(1)
                Text(user.phone.isEmpty ? (user.email ?? "") : PhoneFormat.display(user.phone))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.s8)
            StatusBadge(status, tone: tone)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
