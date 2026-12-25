// AdminPersonView.swift
// Task X3 (Sarah Aljannusani): one person, as an administrator sees them.
//
//   Who they are (number, email, joined, Active / Restricted)
//   Numbers: groups (how many they host), reports about them, reports by them
//   Their groups (→ the group's admin page) and the reports about them
//   Restrict account (7 days / 30 days / until lifted, with Face ID) or Lift restriction
//   Deactivate account (can't use the app at all, with Face ID) or Reactivate account
//
// Key facts only, never their messages or other private details.

import SwiftUI

struct AdminPersonView: View {
    @State var user: AppUser
    /// Tells the Accounts list about the saved change.
    var onChange: (AppUser) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @State private var model: AdminPersonViewModel?
    /// For an administrator's page: their lines in the action log, newest first.
    @State private var staffLog: [AdminAction]?
    @State private var showRestrict = false
    @State private var confirmLift = false
    @State private var confirmDeactivate = false
    @State private var confirmReactivate = false
    /// The optional reason typed in the Deactivate alert.
    @State private var deactivateNote = ""
    @State private var isWorking = false
    @State private var error: String?
    /// "Sarah is restricted until Sat 26 Dec." after it was saved.
    @State private var done: String?
    /// Lifting is good news (green); restricting is just confirmed (navy, not "success").
    @State private var doneIsGood = false

    private var isAdmin: Bool { user.role == .admin }

    var body: some View {
        List {
            header
            // A staff account has no groups or reports: show what they did instead.
            if isAdmin { staffActivity } else { numbers }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            if let done {
                Label(done, systemImage: doneIsGood ? "checkmark.circle" : "info.circle")
                    .foregroundStyle(doneIsGood ? Color.benah.success : Color.benah.brandNavy)
            }
            if !isAdmin {
                groups
                reports
            }
            actions
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .tint(Color.benah.brandNavy)
        .navigationTitle("")   // the header card shows who it is, like the member pages
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model?.load() }
        .task {
            // Runs again each time this screen comes back into view (e.g. after deleting a
            // group or restricting someone), so the list is never out of date.
            if let model { await model.load(); return }
            let model = AdminPersonViewModel(store: session.store, userId: user.id)
            self.model = model
            await model.load()
        }
        .sheet(isPresented: $showRestrict) {
            AdminRestrictSheet(user: user) { length, note in
                await restrict(for: length, note: note)
            }
        }
        .alert("Deactivate \(user.firstName)'s account?", isPresented: $confirmDeactivate) {
            TextField("Reason (optional)", text: $deactivateNote)
            Button("Deactivate", role: .destructive) { Task { await deactivate() } }
            Button("Cancel", role: .cancel) { deactivateNote = "" }
        } message: {
            Text("\(user.firstName) can't use Benah at all until you reactivate the account. Their groups and payments are kept. They see the reason you write.")
        }
        .alert("Reactivate \(user.firstName)'s account?", isPresented: $confirmReactivate) {
            Button("Reactivate") { Task { await reactivate() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(user.firstName) can use Benah again straight away, and is told by a notification.")
        }
        .alert("Lift the restriction on \(user.firstName)?", isPresented: $confirmLift) {
            Button("Lift restriction") { Task { await lift() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They can create and join groups again straight away, and they're told by a notification.")
        }
    }

    // MARK: Sections

    private var header: some View {
        Section {
            VStack(spacing: Space.s8) {
                AvatarView(initials: user.initials, size: .large)
                Text(user.fullName)
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .multilineTextAlignment(.center)
                Text(contactLine)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: Space.s8) {
                    StatusBadge(AdminAccountsViewModel.statusText(for: user),
                                tone: AdminAccountsViewModel.statusTone(for: user))
                }
                if let text = AdminAccountsViewModel.deactivationText(for: user) {
                    Text(text + (user.deactivationNote.map { ". Reason: \($0)" } ?? ""))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                }
                if let text = AdminAccountsViewModel.restrictionText(for: user) {
                    Text(text + (user.restrictionNote.map { ". Reason: \($0)" } ?? ""))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
        .listRowInsets(EdgeInsets(top: Space.s24, leading: Space.s16, bottom: Space.s16, trailing: Space.s16))
    }

    private var contactLine: String {
        var parts: [String] = []
        if !user.phone.isEmpty { parts.append(PhoneFormat.display(user.phone)) }
        if let email = user.email, !email.isEmpty { parts.append(email) }
        parts.append("Joined \(user.createdAt.formatted(.dateTime.day().month(.abbreviated).year()))")
        return parts.joined(separator: " · ")
    }

    /// An administrator: "Staff account", how many actions, and the latest five.
    private var staffActivity: some View {
        Section {
            LabeledContent("Role", value: "Administrator")
            LabeledContent("Actions in the log", value: staffLog.map { "\($0.count)" } ?? "…")
            if let staffLog, !staffLog.isEmpty {
                ForEach(staffLog.prefix(5)) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.title)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Spacer()
                            Text(entry.createdAt.formatted(.dateTime.day().month(.abbreviated)))
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textTertiary)
                        }
                        Text(entry.personName.map { "\($0) · \(entry.targetName)" } ?? entry.targetName)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("Staff activity")
        }
        .benahFont(.bodyM)
        .task {
            guard staffLog == nil else { return }
            let entries = (try? await session.store.list(AdminAction.self, in: FirestorePath.adminLog,
                                                         whereField: "adminId", equals: user.id)) ?? []
            staffLog = entries.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private var numbers: some View {
        Section {
            let loading = model?.isLoading ?? true
            LabeledContent("Groups") {
                Text(loading ? "…" : "\(model?.groups.count ?? 0) (\(model?.hostingCount ?? 0) hosting)")
            }
            LabeledContent("Reports about \(user.firstName)") {
                Text(loading ? "…" : "\(model?.reportsAbout.count ?? 0)")
            }
            LabeledContent("Reports by \(user.firstName)") {
                Text(loading ? "…" : "\(model?.reportsBy.count ?? 0)")
            }
        }
        .benahFont(.bodyM)
    }

    @ViewBuilder private var groups: some View {
        if let groups = model?.groups, !groups.isEmpty {
            Section("Groups") {
                ForEach(groups) { group in
                    NavigationLink {
                        AdminGroupDetailView(group: group, people: [user.id: user])
                    } label: {
                        AdminGroupRow(group: group,
                                      hostName: group.hostId == user.id ? user.fullName : nil,
                                      openReports: 0)
                    }
                }
            }
        }
    }

    @ViewBuilder private var reports: some View {
        if let reports = model?.reportsAbout, !reports.isEmpty {
            Section("Reports about \(user.firstName)") {
                ForEach(reports.prefix(10)) { report in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(report.reason)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Spacer()
                            StatusBadge(report.status == .open ? "Open" : "Resolved",
                                        tone: report.status == .open ? .warning : .neutral, showsDot: false)
                        }
                        Text(reportLine(report))
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if isAdmin {
            Section {
                EmptyView()
            } footer: {
                Text("This is an administrator account. Administrators are managed in the Firebase console.")
            }
        } else {
            Section {
                if user.isDeactivated {
                    // Switched off: the only thing to do is switch it back on.
                    Button { confirmReactivate = true } label: {
                        actionLabel("Reactivate account", icon: .check)
                    }
                    .disabled(isWorking)
                } else {
                    if user.isLimited {
                        Button { confirmLift = true } label: {
                            actionLabel("Lift restriction", icon: .check)
                        }
                        .disabled(isWorking)
                    } else {
                        Button(role: .destructive) { showRestrict = true } label: {
                            actionLabel("Restrict account", icon: .ban)
                        }
                        .disabled(isWorking)
                    }
                    Button(role: .destructive) { confirmDeactivate = true } label: {
                        actionLabel("Deactivate account", icon: .shield)
                    }
                    .disabled(isWorking)
                }
            } footer: {
                Text("Every action asks for Face ID, tells \(user.firstName) by a notification and is saved in the action log.")
            }
        }
    }

    private func reportLine(_ report: Report) -> String {
        var parts = ["By \(report.reporterName)"]
        if let group = report.groupName, !group.isEmpty { parts.append(group) }
        parts.append(report.createdAt.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }

    private func actionLabel(_ title: String, icon: BenahIcon) -> some View {
        HStack(spacing: Space.s12) {
            BenahIconView(icon, size: 18)
            Text(title).benahFont(.bodyMStrong)
            Spacer()
            if isWorking { ProgressView() }
        }
    }

    // MARK: Actions

    private func restrict(for length: RestrictionLength, note: String) async -> Bool {
        guard let service = session.adminService else { return false }
        guard await AdminService.confirmWithFaceID("Restrict \(user.fullName)") else {
            error = AdminError.notConfirmed.errorDescription
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            user = try await service.restrict(user, for: length, note: note)
            onChange(user)
            error = nil
            done = (AdminAccountsViewModel.restrictionText(for: user) ?? "Restricted")
                .replacingOccurrences(of: "Restricted", with: "\(user.firstName) is restricted", options: .anchored)
                + ". They were told by a notification."
            doneIsGood = false
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func deactivate() async {
        guard let service = session.adminService else { return }
        let note = deactivateNote
        deactivateNote = ""
        guard await AdminService.confirmWithFaceID("Deactivate \(user.fullName)") else {
            error = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            user = try await service.deactivate(user, note: note)
            onChange(user)
            error = nil
            done = "\(user.firstName)'s account is deactivated. They were told by a notification."
            doneIsGood = false
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func reactivate() async {
        guard let service = session.adminService else { return }
        guard await AdminService.confirmWithFaceID("Reactivate \(user.fullName)") else {
            error = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            user = try await service.reactivate(user)
            onChange(user)
            error = nil
            done = "\(user.firstName)'s account is active again. They were told by a notification."
            doneIsGood = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func lift() async {
        guard let service = session.adminService else { return }
        guard await AdminService.confirmWithFaceID("Lift the restriction on \(user.fullName)") else {
            error = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            user = try await service.unrestrict(user)
            onChange(user)
            error = nil
            done = "The restriction was lifted. \(user.firstName) was told by a notification."
            doneIsGood = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Restrict sheet

/// How long, why, and what the person can still do. Confirms with Face ID.
struct AdminRestrictSheet: View {
    let user: AppUser
    /// Returns true when it was saved (then the sheet closes).
    let onConfirm: (RestrictionLength, String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var length: RestrictionLength = .week
    @State private var note = ""
    @State private var isWorking = false
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            List {
                Section("How long") {
                    ForEach(RestrictionLength.allCases) { option in
                        Button { length = option } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title)
                                        .benahFont(.bodyMStrong)
                                        .foregroundStyle(Color.benah.textPrimary)
                                    Text(endText(option))
                                        .benahFont(.caption)
                                        .foregroundStyle(Color.benah.textSecondary)
                                }
                                Spacer()
                                if option == length {
                                    BenahIconView(.check, size: 16).foregroundStyle(Color.benah.brandNavy)
                                }
                            }
                        }
                        .accessibilityAddTraits(option == length ? .isSelected : [])
                    }
                }

                Section {
                    TextField("e.g. Left a Jam'iya after receiving the payout", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                } header: {
                    Text("Reason (optional)")
                } footer: {
                    Text("\(user.firstName) sees this in their notification.")
                }

                Section("What \(user.firstName) can still do") {
                    Text("See and pay their current groups.")
                }
                Section("What they can't") {
                    Text("Create or join new groups.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Restrict \(user.firstName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { confirm = true } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Restrict account") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isWorking)
                .padding(Space.s20)
                .background(.bar)
            }
        }
        .presentationDetents([.large])
        .alert("Restrict \(user.firstName) \(length == .untilLifted ? "until you lift it" : "for \(length.title)")?",
               isPresented: $confirm) {
            Button("Restrict", role: .destructive) {
                Task {
                    isWorking = true
                    let saved = await onConfirm(length, note)
                    isWorking = false
                    if saved { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(endText(length)). \(user.firstName) can't create or join groups until then, and is told by a notification.")
        }
    }

    private func endText(_ option: RestrictionLength) -> String {
        guard let end = option.end(from: .now) else { return "An admin must lift it" }
        return "Ends \(end.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))), by itself"
    }
}
