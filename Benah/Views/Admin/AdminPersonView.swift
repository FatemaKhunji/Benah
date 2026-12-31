// AdminPersonView.swift
// Task X3 (Sarah Aljannusani): one person, as an administrator sees them.
//
//   Who they are (number, email, joined, Active / Restricted)
//   Numbers: groups (how many they host), reports about them, reports by them
//   Their groups (→ the group's admin page) and the reports about them
//   Restrict account (7 days / 30 days / until lifted, with Face ID) or Lift restriction
//
// Key facts only, never their messages or other private details.

import SwiftUI

struct AdminPersonView: View {
    @State var user: AppUser
    /// Tells the Accounts list about the saved change.
    var onChange: (AppUser) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    /// Their groups: only one feature (nil = all).
    @State private var groupFilter: Module?
    /// Which tile is open: their groups, reports about them, or reports they sent.
    @State private var tab: PersonTab = .groups
    /// Reports: All / Open / Resolved.
    @State private var reportFilter: ReportFilter = .all
    enum PersonTab { case groups, about, sent }
    enum ReportFilter: String, CaseIterable { case all = "All", open = "Open", resolved = "Resolved" }
    @State private var model: AdminPersonViewModel?
    /// For an administrator's page: their lines in the action log, newest first.
    @State private var staffLog: [AdminAction]?
    /// The log couldn't be read (so it isn't loading any more).
    @State private var staffLogFailed = false
    /// The private reason, read from restrictions/{uid} (not the public profile).
    @State private var restrictionNote: String?
    @State private var showRestrict = false
    @State private var confirmLift = false
    @State private var isWorking = false
    @State private var error: String?
    /// "Sarah is restricted until Sat 26 Dec." after it was saved.
    @State private var done: String?
    /// Lifting is good news (green); restricting is just confirmed (navy, not "success").
    @State private var doneIsGood = false

    private var isAdmin: Bool { user.role == .admin }
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    /// admins/{uid} of this admin, read by the super admin (on or turned off).
    @State private var staff: StaffRecord?
    /// The first read of `staff` is done, whether it worked or not.
    @State private var staffChecked = false
    private var isLoadingStaff: Bool { isAdmin && canSeeStaffLog && !staffChecked }
    @State private var confirmAccess = false
    private var isMe: Bool { user.id == session.currentUser?.id }
    /// Only the super admin sees other admins' actions; everyone sees their own.
    private var canSeeStaffLog: Bool { isSuperAdmin || isMe }

    var body: some View {
        List {
            header
            // Restrict / Lift (or Deactivate for an admin) right under the name, so a member
            // with many groups doesn't push it to the bottom.
            actions
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            if let done {
                Label(done, systemImage: doneIsGood ? "checkmark.circle" : "info.circle")
                    .foregroundStyle(doneIsGood ? Color.benah.success : Color.benah.brandNavy)
            }
            // A staff account has no groups or reports: show what they did instead.
            // Another admin's activity is only for the super admin (or yourself).
            if isAdmin { if canSeeStaffLog { staffActivity } } else { numbers }
            if !isAdmin {
                switch tab {
                case .groups: groups
                case .about: reportList(model?.reportsAbout ?? [], title: "Reports about \(user.fullName)",
                                        empty: "No reports about \(user.fullName).", byLine: true)
                case .sent: reportList(model?.reportsBy ?? [], title: "Reports sent by \(user.fullName)",
                                       empty: "\(user.fullName) hasn't sent any reports.", byLine: false)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("")   // the header card shows who it is, like the member pages
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model?.load() }
        .task(id: isSuperAdmin) {
            // An admin's staff record (on / turned off), loaded with the page itself so it
            // isn't lost when the list redraws its rows. A failed read keeps the last copy.
            if isAdmin, isSuperAdmin || isMe,
               let saved = await AdminService.staffRecord(for: user.id, store: session.store) {
                staff = saved
            }
            if !Task.isCancelled, isSuperAdmin || isMe { staffChecked = true }
            if user.status == .limited {
                restrictionNote = await AdminService.restrictionNote(for: user.id, store: session.store)
            }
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
        .alert("Lift the restriction on \(user.fullName)?", isPresented: $confirmLift) {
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
                    let status = AdminAccountsViewModel.statusText(for: user)
                    // A super admin shows one badge, not "Admin" and "Super admin".
                    if isLoadingStaff {
                        SkeletonBlock(width: 70, height: 22, cornerRadius: 11).adminSkeletonLabel()
                    } else if staff?.isSuperAdmin == true {
                        StatusBadge("Super admin", tone: .brand)
                    } else {
                        StatusBadge(status, tone: status == "Restricted" ? .danger : status == "Admin" ? .brand : .success)
                    }
                    if staff?.isSuperAdmin != true, staff?.isActive == false {
                        StatusBadge("Deactivated", tone: .neutral)
                    }
                }
                if let text = AdminAccountsViewModel.restrictionText(for: user) {
                    Text(text + (restrictionNote.map { ". Reason: \($0)" } ?? ""))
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
            if isLoadingStaff {
                LabeledContent("Role") { SkeletonBlock(width: 90, height: 14).adminSkeletonLabel() }
            } else {
                LabeledContent("Role", value: staff?.isSuperAdmin == true ? "Super admin" : "Administrator")
            }
            if !canSeeStaffLog {
                Text("Only the super admin can see other admins' actions.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            } else if staffLogFailed {
                Text("Couldn't load their actions. Go back and open this page again.")
                    .foregroundStyle(Color.benah.textSecondary)
            } else if let staffLog {
                LabeledContent("Actions in the log", value: "\(staffLog.count)")
            } else {
                LabeledContent("Actions in the log") { SkeletonBlock(width: 28, height: 14).adminSkeletonLabel() }
                AdminSkeletonRows(count: 3, style: .text)
            }
            if canSeeStaffLog, let staffLog, !staffLog.isEmpty {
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
                if isSuperAdmin, staffLog.count > 5 {
                    NavigationLink("See all \(staffLog.count) actions") {
                        AdminActionLogView(onlyAdminId: user.id)
                    }
                }
            }
        } header: {
            Text("Staff activity")
        }
        .benahFont(.bodyM)
        .task(id: isSuperAdmin) {
            guard canSeeStaffLog, staffLog == nil else { return }
            do {
                let entries = try await session.store.list(AdminAction.self, in: FirestorePath.adminLog,
                                                           whereField: "adminId", equals: user.id)
                staffLog = entries.sorted { $0.createdAt > $1.createdAt }
                staffLogFailed = false
            } catch {
                if !Task.isCancelled { staffLogFailed = true }
            }
        }
    }

    /// The numbers as coloured tiles, not a list of text (30 Dec, Sarah). Reports about them
    /// turn red when there are any.
    private var numbers: some View {
        Section {
            let loading = model?.isLoading ?? true
            let about = model?.reportsAbout.count ?? 0
            HStack(spacing: Space.s12) {
                tileButton(.groups) {
                    AdminInfoTile(icon: .users, label: loading ? "hosting" : "\(model?.hostingCount ?? 0) hosting",
                                  value: loading ? "…" : "\(model?.groups.count ?? 0) groups",
                                  isSelected: tab == .groups, isLoading: loading)
                }
                tileButton(.about) {
                    AdminInfoTile(icon: .flag, label: "about them",
                                  value: loading ? "…" : "\(about) \(about == 1 ? "report" : "reports")",
                                  color: loading ? Color.benah.brandNavy : about > 0 ? Color.benah.danger : Color.benah.success,
                                  tint: loading ? Color.benah.brandNavyTint : about > 0 ? Color.benah.dangerTint : Color.benah.successTint,
                                  isSelected: tab == .about, isLoading: loading)
                }
                tileButton(.sent) {
                    AdminInfoTile(icon: .send, label: "sent by them",
                                  value: loading ? "…" : "\(model?.reportsBy.count ?? 0) sent",
                                  isSelected: tab == .sent, isLoading: loading)
                }
            }
            .adminCardRow()
        }
    }

    /// Tap a tile to see its list under the tiles (30 Dec, Sarah).
    private func tileButton(_ t: PersonTab, @ViewBuilder _ tile: () -> some View) -> some View {
        Button {
            tab = t
            reportFilter = .all
        } label: { tile() }
            .buttonStyle(.plain)
    }

    @ViewBuilder private var groups: some View {
        if model?.isLoading ?? true {
            Section("Groups") { AdminSkeletonRows(count: 3, style: .group) }
        }
        if model?.isLoading == false, model?.groups.isEmpty == true {
            Section("Groups") {
                Text("\(user.fullName) isn't in any group.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        if let all = model?.groups, !all.isEmpty {
            // Sorted by feature with counts, newest first, so a busy member's groups are easy
            // to look through (30 Dec, Sarah).
            let groups = all.filter { groupFilter == nil || $0.module == groupFilter }
                .sorted { $0.createdAt > $1.createdAt }
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s8) {
                        moduleChip(nil, count: all.count)
                        ForEach(Module.allCases, id: \.self) { m in
                            let n = all.filter { $0.module == m }.count
                            if n > 0 { moduleChip(m, count: n) }
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .adminCardRow()
            } header: {
                Text("Groups")
            }
            Section {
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

    private func moduleChip(_ m: Module?, count: Int) -> some View {
        let isOn = groupFilter == m
        let color = m?.homeText ?? Color.benah.brandNavy
        return Button { groupFilter = m } label: {
            Text("\(m?.displayName ?? "All") · \(count)")
                .benahFont(.labelM)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(isOn ? Color.benah.textOnBrand : color)
                .background(isOn ? color : (m?.homeTint ?? Color.benah.brandNavyTint), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Reports about them or sent by them, filtered All / Open / Resolved, each opening
    /// the report itself.
    @ViewBuilder
    private func reportList(_ all: [Report], title: String, empty: String, byLine: Bool) -> some View {
        if model?.isLoading ?? true {
            Section(title) { AdminSkeletonRows(count: 3, style: .text) }
        } else if all.isEmpty {
            Section(title) {
                Text(empty)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        } else {
            let shown = all.filter {
                switch reportFilter {
                case .all: true
                case .open: $0.status == .open
                case .resolved: $0.status != .open
                }
            }.sorted { $0.createdAt > $1.createdAt }
            Section {
                HStack(spacing: Space.s8) {
                    ForEach(ReportFilter.allCases, id: \.self) { f in
                        let n = f == .all ? all.count : all.filter { (f == .open) == ($0.status == .open) }.count
                        reportChip(f, count: n)
                    }
                    Spacer()
                }
                .adminCardRow()
            } header: {
                Text(title)
            }
            Section {
                if shown.isEmpty {
                    Text("None \(reportFilter == .open ? "open" : "resolved").")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                ForEach(shown) { report in
                    NavigationLink { AdminReportDetailView(report: report) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(report.reason)
                                    .benahFont(.bodyMStrong)
                                    .foregroundStyle(Color.benah.textPrimary)
                                Spacer()
                                StatusBadge(report.status == .open ? "Open" : "Resolved",
                                            tone: report.status == .open ? .warning : .neutral, showsDot: false)
                            }
                            Text(reportLine(report, byLine: byLine))
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func reportChip(_ f: ReportFilter, count: Int) -> some View {
        let isOn = reportFilter == f
        let color = f == .open ? Color.benah.warning : Color.benah.brandNavy
        let tint = f == .open ? Color.benah.warningTint : Color.benah.brandNavyTint
        return Button { reportFilter = f } label: {
            Text("\(f.rawValue) · \(count)")
                .benahFont(.labelM)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(isOn ? Color.benah.textOnBrand : color)
                .background(isOn ? color : tint, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private var actions: some View {
        if isAdmin {
            Section {
                if isSuperAdmin, !isMe, isLoadingStaff {
                    SkeletonBlock(height: 52, cornerRadius: 16)
                        .adminCardRow()
                        .adminSkeletonLabel()
                }
                if isSuperAdmin, !isMe, let staff, !staff.isSuperAdmin {
                    if staff.isActive {
                        Button(role: .destructive) { confirmAccess = true } label: {
                            Text("Deactivate admin")
                        }
                        .adminActionButton(.destructive)
                        .disabled(isWorking)
                    } else {
                        Button { confirmAccess = true } label: {
                            Text("Reactivate admin")
                        }
                        .adminActionButton()
                        .disabled(isWorking)
                    }
                }
            } footer: {
                if isSuperAdmin {
                    Text(isMe ? "You're the super admin. New admin accounts are made in the Firebase console."
                              : "A deactivated admin can't open the admin screens or see any member's details until you reactivate them. Saved in the action log.")
                } else {
                    Text("This is an administrator account. Ask the super admin to add, deactivate or remove admins.")
                }
            }
            .alert(staff?.isActive == false ? "Reactivate \(user.fullName) as an admin?"
                                            : "Deactivate \(user.fullName) as an admin?",
                   isPresented: $confirmAccess) {
                if staff?.isActive == false {
                    Button("Reactivate") { Task { await setAccess(true) } }
                } else {
                    Button("Deactivate", role: .destructive) { Task { await setAccess(false) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(staff?.isActive == false
                     ? "They can use the admin screens again straight away."
                     : "They're signed out of the admin screens straight away. Nothing they did is deleted.")
            }
        } else {
            Section {
                if user.isLimited {
                    Button { confirmLift = true } label: {
                        Text("Lift restriction")
                    }
                    .adminActionButton()
                    .disabled(isWorking)
                } else {
                    // The same light-red button as in the Restrict sheet.
                    Button(role: .destructive) { showRestrict = true } label: {
                        Text("Restrict account")
                    }
                    .adminActionButton(.destructive)
                    .disabled(isWorking)
                }
            } footer: {
                Text("Every action asks for Face ID, tells \(user.fullName) by a notification and is saved in the action log.")
            }
        }
    }

    private func reportLine(_ report: Report, byLine: Bool = true) -> String {
        var parts: [String] = []
        if byLine { parts.append("By \(report.reporterName)") }
        else if let about = report.aboutName, !about.isEmpty { parts.append("About \(about)") }
        if let group = report.groupName, !group.isEmpty { parts.append(group) }
        parts.append(report.createdAt.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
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
            restrictionNote = AdminService.clean(note)
            onChange(user)
            error = nil
            done = (AdminAccountsViewModel.restrictionText(for: user) ?? "Restricted")
                .replacingOccurrences(of: "Restricted", with: "\(user.fullName) is restricted", options: .anchored)
                + ". They were told by a notification."
            doneIsGood = false
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func setAccess(_ isOn: Bool) async {
        guard let service = session.adminService else { return }
        let reason = isOn ? "Reactivate \(user.fullName) as an admin" : "Deactivate \(user.fullName) as an admin"
        guard await AdminService.confirmWithFaceID(reason) else {
            error = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.setAdminAccess(isOn, for: user)
            staff?.active = isOn
            error = nil
            done = isOn ? "\(user.fullName) can use the admin screens again." : "\(user.fullName) is deactivated."
            doneIsGood = isOn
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
            restrictionNote = nil
            onChange(user)
            error = nil
            done = "The restriction was lifted. \(user.fullName) was told by a notification."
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
                Section("How long?") {
                    ForEach(RestrictionLength.allCases) { option in
                        let isOn = option == length
                        Button { length = option } label: {
                            HStack(spacing: Space.s12) {
                                RadioMark(isOn: isOn)
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.benah.dangerTint)
                                    .frame(width: 36, height: 36)
                                    .overlay {
                                        Image(systemName: option == .untilLifted ? "lock" : "clock")
                                            .foregroundStyle(Color.benah.danger)
                                    }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title)
                                        .benahFont(.bodyMStrong)
                                        .foregroundStyle(Color.benah.textPrimary)
                                    Text(endText(option))
                                        .benahFont(.caption)
                                        .foregroundStyle(Color.benah.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(Space.s12)
                            .background(isOn ? Color.benah.dangerTint : Color.benah.bgSurface,
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(isOn ? Color.benah.danger : Color.benah.borderDefault, lineWidth: isOn ? 2 : 1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .adminCardRow()
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }

                Section {
                    NoteField(placeholder: "What happened, e.g. not paying on time", text: $note,
                              color: Color.benah.danger, tint: Color.benah.dangerTint)
                    AdminReasonMenu(note: $note, reasons: AdminNoteTemplates.behaviour)
                } header: {
                    Text("Reason (optional)")
                } footer: {
                    Text("\(user.fullName) sees this in their notification.")
                }

                Section("What \(user.fullName) can still do") {
                    canRow("See their groups", icon: "eye", allowed: true)
                    canRow("Pay what they owe", icon: "banknote", allowed: true)
                    canRow("Keep running the groups they host now", icon: "person.2", allowed: true)
                }
                Section("What they can't") {
                    canRow("Create a new group", icon: "plus.circle", allowed: false)
                    canRow("Join with a code", icon: "number", allowed: false)
                    canRow("Accept an invitation", icon: "envelope.open", allowed: false)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Restrict \(user.fullName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { confirm = true } label: {
                    if isWorking { ProgressView().tint(Color.benah.danger) } else { Text("Restrict account") }
                }
                // The same light-red button as on the person's page.
                .buttonStyle(.benah(.destructive))
                .disabled(isWorking)
                .padding(Space.s20)
                .background(.bar)
            }
        }
        .presentationDetents([.large])
        .alert("Restrict \(user.fullName) \(length == .untilLifted ? "until you lift it" : "for \(length.title)")?",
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
            Text("\(endText(length)). \(user.fullName) can't create, join or accept new groups until then, and is told by a notification.")
        }
    }

    /// ✓ in green or ✕ in red, with an icon for the thing itself.
    private func canRow(_ text: String, icon: String, allowed: Bool) -> some View {
        let color = allowed ? Color.benah.success : Color.benah.danger
        return HStack(spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(allowed ? Color.benah.successTint : Color.benah.dangerTint)
                .frame(width: 36, height: 36)
                .overlay { Image(systemName: icon).foregroundStyle(color) }
            Text(text)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textPrimary)
            Spacer()
            Image(systemName: allowed ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(text): \(allowed ? "still allowed" : "not allowed")")
    }

    private func endText(_ option: RestrictionLength) -> String {
        guard let end = option.end(from: .now) else { return "An admin must lift it" }
        return "Ends \(end.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))), by itself"
    }
}
