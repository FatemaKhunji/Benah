// AdminManageView.swift
// Task X5 (Sarah Aljannusani): the Manage tab.
//
//   Feature status · pause creating and joining in Jam'iya, Lammah or Qattah while it has a
//                    problem (emergency mode). Existing groups keep working; members see why.
//   Announcements  · one short message at the top of every member's Home, until you end it.
//   Action log     · every admin action: who did what, to whom, when (append-only).

import SwiftUI

struct AdminManageView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @State private var status = FeatureStatus()
    @State private var announcements: [Announcement] = []
    @State private var pauseTarget: Module?
    @State private var resumeTarget: Module?
    @State private var pauseMessage = ""
    @State private var showCompose = false
    @State private var ending: Announcement?
    @State private var isWorking = false
    @State private var error: String?
    @State private var done: String?

    private var active: [Announcement] {
        announcements.filter { $0.isShowing() }.sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        List {
            Section {
                AdminHeader(overline: "Keep Benah running", title: "Manage")
                    .adminListHeaderRow()
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            if let done {
                Label(done, systemImage: "info.circle")
                    .foregroundStyle(Color.benah.brandNavy)
            }
            features
            announcementsSection
            Section {
                NavigationLink { AdminActionLogView() } label: {
                    ProfileRow(icon: .clock, title: "Action log",
                               subtitle: isSuperAdmin ? "Every admin action: who, what, when"
                                                      : "Your admin actions: what, when")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Manage")
        .toolbar(.hidden, for: .navigationBar)
        .task {
            do {
                for try await saved in session.store.listen(FeatureStatus.self, at: FirestorePath.featureStatus) {
                    status = saved ?? FeatureStatus()
                }
            } catch {
                self.error = "Couldn't load the feature status."
            }
        }
        .task {
            do {
                for try await items in session.store.listen(Announcement.self, in: FirestorePath.announcements) {
                    announcements = items
                }
            } catch {
                self.error = "Couldn't load announcements."
            }
        }
        .sheet(isPresented: $showCompose) {
            AdminAnnouncementSheet { title, body, length in await post(title: title, body: body, length: length) }
        }
        .alert("Pause \(pauseTarget?.displayName ?? "")?", isPresented: Binding(
            get: { pauseTarget != nil }, set: { if !$0 { pauseTarget = nil } })) {
            TextField("Message for members (optional)", text: $pauseMessage)
            Button("Pause", role: .destructive) {
                if let module = pauseTarget { Task { await setPaused(module, true) } }
            }
            Button("Cancel", role: .cancel) { pauseMessage = "" }
        } message: {
            Text("Nobody can create or join a \(pauseTarget?.displayName ?? "") until you turn it back on. Groups that already exist keep working, and members see a note.")
        }
        .alert("Turn \(resumeTarget?.displayName ?? "") back on?", isPresented: Binding(
            get: { resumeTarget != nil }, set: { if !$0 { resumeTarget = nil } })) {
            Button("Turn on") {
                if let module = resumeTarget { Task { await setPaused(module, false) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Members can create and join again straight away.")
        }
        .alert("End this announcement?", isPresented: Binding(
            get: { ending != nil }, set: { if !$0 { ending = nil } })) {
            Button("End it", role: .destructive) {
                if let item = ending { Task { await end(item) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It disappears from every member's Home.")
        }
    }

    // MARK: Feature status

    private var features: some View {
        Section {
            ForEach(Module.allCases, id: \.self) { module in
                let paused = status.isPaused(module)
                HStack(spacing: Space.s12) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(module.tint)
                        .frame(width: 36, height: 36)
                        .overlay { BenahIconView(module.icon, size: 18).foregroundStyle(module.color) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(module.displayName)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(paused ? "Paused: no new groups or joining" : "Working normally")
                            .benahFont(.caption)
                            .foregroundStyle(paused ? Color.benah.danger : Color.benah.textSecondary)
                    }
                    Spacer()
                    Button(paused ? "Turn on" : "Pause") {
                        error = nil
                        if paused { resumeTarget = module } else { pauseMessage = ""; pauseTarget = module }
                    }
                    .benahFont(.labelM)
                    .buttonStyle(.bordered)
                    .tint(paused ? Color.benah.success : Color.benah.danger)
                    .disabled(isWorking)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Feature status")
        } footer: {
            Text("Use Pause only when a feature has a problem. Existing groups, payments and history are never touched.")
        }
    }

    // MARK: Announcements

    private var announcementsSection: some View {
        Section {
            if active.isEmpty {
                Text("No announcement is showing.")
                    .foregroundStyle(Color.benah.textSecondary)
            } else {
                ForEach(active) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.title)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Spacer()
                            Button("End") { ending = item }
                                .benahFont(.labelM)
                                .foregroundStyle(Color.benah.danger)
                                .buttonStyle(.plain)
                        }
                        if !item.body.isEmpty {
                            Text(item.body)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Text("By \(item.adminName) · \(item.createdAt.formatted(.relative(presentation: .named)))"
                             + (item.endsAt.map { " · Ends \($0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))" } ?? ""))
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textTertiary)
                    }
                }
            }
            Button { showCompose = true } label: {
                Label("New announcement", systemImage: "plus")
            }
            .disabled(isWorking)
        } header: {
            Text("Announcements")
        } footer: {
            Text("Shows at the top of every member's Home until its end time, or until you end it.")
        }
    }

    // MARK: Actions

    private func setPaused(_ module: Module, _ paused: Bool) async {
        guard let service = session.adminService else { return }
        guard await AdminService.confirmWithFaceID(paused ? "Pause \(module.displayName)" : "Turn \(module.displayName) back on") else {
            error = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false; pauseMessage = "" }
        do {
            try await service.setPaused(module, paused, message: pauseMessage)
            done = paused ? "\(module.displayName) is paused. Members see a note on that tab."
                          : "\(module.displayName) is working again."
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func post(title: String, body: String, length: AnnouncementLength) async -> Bool {
        guard let service = session.adminService else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let ends = length.end(from: .now)
            try await service.announce(title: title, body: body, endsAt: ends)
            done = "Posted. Members see it at the top of Home"
                + (ends.map { " until \($0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))." } ?? ".")
            error = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func end(_ item: Announcement) async {
        guard let service = session.adminService else { return }
        do {
            try await service.end(item)
            done = "The announcement was ended."
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Title + message, with a preview of how members will see it.
struct AdminAnnouncementSheet: View {
    let onPost: (String, String, AnnouncementLength) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var message = ""
    @State private var length: AnnouncementLength = .untilEnded
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            List {
                Section("Title") {
                    TextField("e.g. Payments are slow today", text: $title)
                }
                Section {
                    TextField("e.g. We're fixing it. Your money is safe.", text: $message, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("Message (optional)")
                }
                Section {
                    Picker("Show for", selection: $length) {
                        ForEach(AnnouncementLength.allCases) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text(length == .untilEnded ? "It shows until you end it in Manage."
                                               : "It disappears by itself after \(length.title). You can still end it sooner.")
                }
                if !title.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section("Members will see") {
                        AnnouncementCard(title: title, message: message)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("New announcement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isWorking ? "Posting…" : "Post") {
                        Task {
                            isWorking = true
                            let posted = await onPost(title, message, length)
                            isWorking = false
                            if posted { dismiss() }
                        }
                    }
                    .disabled(isWorking || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Action log

struct AdminActionLogView: View {
    @Environment(AppSession.self) private var session
    /// The super admin reads every line; other admins only their own (the rules check it).
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    /// The super admin can show one admin's lines only (nil = everyone).
    @State private var onlyAdminId: String?

    init(onlyAdminId: String? = nil) {
        _onlyAdminId = State(initialValue: onlyAdminId)
    }
    @State private var entries: [AdminAction] = []
    @State private var isLoading = true
    @State private var error: String?

    var body: some View {
        List {
            Section {
                AdminHeader(overline: isSuperAdmin ? "Every admin action" : "Your admin actions",
                            title: "Action log")
                    .adminListHeaderRow()
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            if isSuperAdmin, admins.count > 1 {
                Section {
                    Picker("Admin", selection: $onlyAdminId) {
                        Text("Everyone").tag(String?.none)
                        ForEach(admins, id: \.id) { admin in
                            Text(admin.name).tag(Optional(admin.id))
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            Section {
                if isLoading {
                    AdminSkeletonRows()
                } else if shown.isEmpty {
                    Text("Nothing yet. Each restrict, removal, report and announcement is listed here.")
                        .foregroundStyle(Color.benah.textSecondary)
                } else {
                    ForEach(shown) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(entry.title)
                                    .benahFont(.bodyMStrong)
                                    .foregroundStyle(Color.benah.textPrimary)
                                Spacer()
                                Text(entry.createdAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textTertiary)
                            }
                            Text(AdminActionLogView.line(for: entry))
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } footer: {
                Text(isSuperAdmin
                     ? "Lines can't be changed or deleted, not even by an admin."
                     : "Lines can't be changed or deleted. Only the super admin sees every admin's actions.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: isSuperAdmin) { await load() }
    }

    private var shown: [AdminAction] {
        guard let onlyAdminId else { return entries }
        return entries.filter { $0.adminId == onlyAdminId }
    }

    /// Each admin once, with the newest name they used (entries are newest first).
    private var admins: [(id: String, name: String)] {
        var seen = Set<String>()
        var result: [(id: String, name: String)] = []
        for entry in entries where seen.insert(entry.adminId).inserted {
            result.append((entry.adminId, entry.adminName))
        }
        return result.sorted { $0.name < $1.name }
    }

    private func load() async {
        do {
            let all: [AdminAction]
            if isSuperAdmin {
                all = try await session.store.list(AdminAction.self, in: FirestorePath.adminLog)
            } else {
                guard let me = session.currentUser?.id else { return }
                all = try await session.store.list(AdminAction.self, in: FirestorePath.adminLog,
                                                   whereField: "adminId", equals: me)
            }
            entries = all.sorted { $0.createdAt > $1.createdAt }
            error = nil
        } catch {
            self.error = "Couldn't load the action log."
        }
        isLoading = false
    }

    /// "Benah Admin → Sarah aljannusani in Family circle · 7 days · Fake name"
    nonisolated static func line(for entry: AdminAction) -> String {
        var parts = ["By \(entry.adminName)"]
        if let person = entry.personName {
            parts.append("\(person) · \(entry.targetName)")
        } else {
            parts.append(entry.targetName)
        }
        if let note = entry.note, !note.isEmpty { parts.append(note) }
        return parts.joined(separator: " · ")
    }
}
