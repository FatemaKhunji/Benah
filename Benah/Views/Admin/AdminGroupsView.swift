// AdminGroupsView.swift
// Task X3 (Sarah Aljannusani): every group on Benah, opened from the Overview numbers.
//
//   Jam'iya · Lammah · Qattah, then All / Running / Waiting / Finished (each feature in its
//   own words), a search bar (group or host name) → the group's admin page.

import SwiftUI

struct AdminGroupsView: View {
    @State var module: Module = .jamiya
    @State var phase: GroupPhase? = nil

    @Environment(AppSession.self) private var session
    @State private var model: AdminGroupsViewModel?
    @State private var search = ""
    @State private var searchY: CGFloat = .greatestFiniteMagnitude

    /// Nothing could be loaded: the error says so, not "No groups here" or "· 0".
    private var loadFailed: Bool { model?.error != nil && model?.groups.isEmpty == true }
    /// The model once it has its groups, for the counts.
    private var loaded: AdminGroupsViewModel? { model?.isLoading == false && !loadFailed ? model : nil }

    var body: some View {
        List {
            Section {
                AdminHeader(overline: "Every group on Benah", title: "Groups")
                    .adminListHeaderRow()
            }
            // Search, then the feature, then the chips: one block, close together (like the action log).
            Section {
                AdminSearchRow(text: $search, prompt: "Group or host name", y: $searchY)
                Picker("Feature", selection: $module) {
                    ForEach(Module.allCases, id: \.self) { m in
                        Text(loaded.map { "\(m.displayName) · \($0.count(m))" } ?? m.displayName).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .adminCardRow()

                phaseChips
                    .adminCardRow()
            }

            if let error = model?.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }

            let groups = model?.shown(module, phase: phase, search: search) ?? []
            Section {
                if model?.isLoading ?? true {
                    AdminSkeletonRows(count: 6, style: .group)
                } else if loadFailed {
                    EmptyView()   // the error above says it
                } else if groups.isEmpty {
                    Text(search.isEmpty ? "No \(module.displayName) groups here." : "Nothing matches \"\(search)\".")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                } else {
                    ForEach(groups) { group in
                        NavigationLink {
                            AdminGroupDetailView(group: group, people: model?.people ?? [:])
                        } label: {
                            AdminGroupRow(group: group, hostName: model?.name(of: group.hostId),
                                          openReports: model?.openReports[group.id] ?? 0)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminStickySearch(text: $search, prompt: "Group or host name", rowY: searchY)
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("")   // the page has its own big title, like the member pages
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model?.load() }
        .onChange(of: module) { _, newModule in
            if let phase, !GroupPhase.phases(for: newModule).contains(phase) { self.phase = nil }
        }
        .task {
            // Runs again each time this screen comes back into view (e.g. after deleting a
            // group or restricting someone), so the list is never out of date.
            if let model { await model.load(); return }
            let model = AdminGroupsViewModel(store: session.store)
            self.model = model
            await model.load()
        }
    }

    private var phaseChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s8) {
                chip("All", count: loaded?.count(module), isOn: phase == nil) { phase = nil }
                ForEach(GroupPhase.phases(for: module)) { p in
                    chip(p.title(for: module), count: loaded?.count(module, phase: p), isOn: phase == p) { phase = p }
                }
            }
        }
    }

    private func chip(_ title: String, count: Int?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(count.map { "\(title) · \($0)" } ?? title)
                .benahFont(.labelM)
                .padding(.horizontal, Space.s12)
                .padding(.vertical, Space.s8)
                .foregroundStyle(isOn ? Color.benah.textOnBrand : Color.benah.textPrimary)
                .background(isOn ? Color.benah.brandNavy : Color.benah.brandNavyTint, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Name, host and members, money / progress, status and open reports.
struct AdminGroupRow: View {
    let group: AdminGroup
    var hostName: String?
    var openReports: Int

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(group.module.homeTint)
                .frame(width: 40, height: 40)
                .overlay { BenahIconView(group.module.icon, size: 18).foregroundStyle(group.module.homeText) }
            // The status is beside the name only, so the lines under it have the whole width.
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: Space.s8) {
                    Text(group.name)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    StatusBadge(group.phase.title(for: group.module),
                                tone: group.isFinished ? .neutral : group.module.badgeTone)
                }
                Text(hostLine)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(2)
                Text(group.summary)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(2)
                if openReports > 0 {
                    StatusBadge(openReports == 1 ? "1 report" : "\(openReports) reports", tone: .danger, showsDot: false)
                        .padding(.top, 4)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var hostLine: String {
        let members = group.memberIds.count == 1 ? "1 member" : "\(group.memberIds.count) members"
        guard let hostName else { return members }
        return "Host: \(hostName) · \(members)"
    }
}
