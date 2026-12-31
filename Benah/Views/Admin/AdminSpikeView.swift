// AdminSpikeView.swift
// Task X1 (Sarah Aljannusani): opened from "7 reports in Jam'iya in the last hour" in Needs you.
//
//   ┌ What they have in common, and where to look first (AdminReportSpike)
//   ├ Take the ones nobody has taken, in one tap
//   ├ Each group: its reports, and its review page once you've taken a report about it
//   └ Last resort: the pause controls in Manage

import SwiftUI

struct AdminSpikeView: View {
    let module: Module
    /// The oldest report the card counted, so the page shows the same ones however long it's open.
    let since: Date
    let onOpenManage: () -> Void

    @Environment(AppSession.self) private var session
    @State private var reports: [Report] = []
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var error: String?
    @State private var done: String?

    private var myId: String { session.currentUser?.id ?? "" }

    var body: some View {
        let spike = AdminReportSpike(module, in: reports, since: since, me: myId)
        List {
            Section {
                AdminHeader(overline: "\(module.displayName) · since \(since.formatted(date: .omitted, time: .shortened))",
                            title: isLoading ? "Reports" : spike.reports.count == 1 ? "1 report" : "\(spike.reports.count) reports")
                    .adminListHeaderRow()
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            if let done {
                Label(done, systemImage: "checkmark.circle")
                    .foregroundStyle(Color.benah.success)
            }
            if isLoading {
                Section { AdminSkeletonRows() }
            } else if !spike.reports.isEmpty {
                startHere(spike)
                ForEach(spike.groups) { group in groupSection(group) }
                lastResort
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                for try await items in session.store.listen(Report.self, in: FirestorePath.reports) {
                    reports = items
                    isLoading = false
                }
            } catch {
                self.error = "Couldn't load reports. Check the connection and open this page again."
                isLoading = false
            }
        }
    }

    // MARK: Sections

    private func startHere(_ spike: AdminReportSpike) -> some View {
        let waiting = spike.takeable
        return Section {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(spike.summary)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(spike.advice)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textPrimary)
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.benah.warningTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .adminCardRow()
            if !waiting.isEmpty {
                Button { Task { await take(waiting) } } label: {
                    if isWorking { ProgressView() } else {
                        Text(waiting.count == 1 ? "Take 1 report" : "Take \(waiting.count) reports")
                    }
                }
                .adminActionButton()
                .disabled(isWorking)
            }
        } header: {
            Text("Start here")
        } footer: {
            if !waiting.isEmpty {
                Text("Nobody has taken these yet. They move to your Mine list, and only you can act on those groups until you give them back.")
            }
        }
    }

    private func groupSection(_ group: AdminReportSpike.GroupReports) -> some View {
        Section {
            ForEach(group.reports) { report in
                NavigationLink { AdminReportDetailView(report: report) } label: {
                    AdminReportRow(report: report, me: myId)
                }
            }
            if group.groupId != nil, let report = group.reports.first {
                switch group.control {
                case .allowed:
                    NavigationLink { AdminSpikeGroupPage(report: report) } label: {
                        Label("Check this group", systemImage: "checkmark.shield")
                            .benahFont(.labelM)
                            .foregroundStyle(Color.benah.brandNavy)
                    }
                    .accessibilityLabel("Check \(group.name)")
                case .takeFirst:
                    locked("Take a report about this group to act on it.", icon: "lock")
                case .handled(let name):
                    locked("\(name) is handling this group. You can act on it once they give it back.", icon: "person.crop.circle")
                }
            }
        } header: {
            Text("\(group.name) · \(group.reports.count)")
        }
    }

    private func locked(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .benahFont(.caption)
            .foregroundStyle(Color.benah.textSecondary)
    }

    private var lastResort: some View {
        Section {
            Button(action: onOpenManage) {
                AdminControlCard(title: "Pause controls",
                                 detail: "In Manage. A pause stops new \(module.pluralName) or joining for many people.",
                                 icon: .lock, color: Color.benah.danger, tint: Color.benah.dangerTint,
                                 showsChevron: true)
            }
            .buttonStyle(.plain)
            .adminCardRow()
        } header: {
            Text("Last resort")
        }
    }

    // MARK: Actions

    /// Takes them one by one: another admin may have taken some a moment ago.
    private func take(_ waiting: [Report]) async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        done = nil
        error = nil
        var taken = 0
        var problem: String?
        for report in waiting {
            do {
                _ = try await service.take(report)
                taken += 1
            } catch {
                problem = error.localizedDescription
            }
        }
        if taken > 0 { done = taken == 1 ? "You took 1 report." : "You took \(taken) reports." }
        if let problem { error = "\(waiting.count - taken) not taken: \(problem)" }
    }
}

/// Loads the group and its members' names, then shows its review page.
private struct AdminSpikeGroupPage: View {
    let report: Report

    @Environment(AppSession.self) private var session
    @State private var group: AdminGroup?
    @State private var names: [String: AppUser] = [:]
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading {
                AdminGroupPageSkeleton()
            } else if let group {
                AdminGroupReviewView(group: group, names: names)
            } else {
                Text("Couldn't open this group. It may have been deleted.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .padding(Space.s20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .task {
            guard group == nil else { return }
            let found = await session.adminService?.group(for: report)
            for id in Set((found?.memberIds ?? []) + [found?.hostId].compactMap { $0 }) {
                names[id] = try? await session.store.get(AppUser.self, at: FirestorePath.user(id))
            }
            group = found
            isLoading = false
        }
    }
}
