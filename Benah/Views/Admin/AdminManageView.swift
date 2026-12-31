// AdminManageView.swift
// Task X5 (Sarah Aljannusani): the Manage tab.
//
//   Announcements  · (below)
//   Groups         · every group: Under review, close; the super admin can also delete a fake one.
//   Action log     · (below)
//   Emergency controls (last, "Last resort") · pause creating and/or joining in Jam'iya, Lammah or Qattah for a
//                    reason (security → only accounts newer than 7 days; technical problem →
//                    everyone), until a time (it ends by itself). Normal admins: 1 hour at
//                    most. A confirm step shows exactly what stops and what keeps working.
//                    Existing groups and payments always work; members see why.
//   Announcements  · one short message at the top of every member's Home, until you end it.
//                    Important ones can't be closed by members; the switch is on each row.
//   Action log     · every admin action: who did what, to whom, when (append-only). Only the
//                    super admin has it here; the others see their own in Profile.

import SwiftUI

struct AdminManageView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @State private var status = FeatureStatus()
    @State private var announcements: [Announcement] = []
    /// Grey shapes until each is here, so the page never says "Working normally" or "No
    /// announcement is showing" before it knows.
    @State private var statusLoad = AdminLoad.loading
    @State private var announcementsLoad = AdminLoad.loading
    @State private var pauseTarget: Module?
    @State private var resumeTarget: Module?
    @State private var showCompose = false
    @State private var ending: Announcement?
    @State private var isWorking = false
    @State private var error: String?
    @State private var done: String?

    private var active: [Announcement] {
        announcements.filter { $0.isShowing() }.sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        // Looks again when a pause or an announcement ends by itself (FeatureFlags waits for it).
        let _ = (FeatureFlags.shared.status, FeatureFlags.shared.announcements)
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
            announcementsSection
            groupsSection
            // Other admins have their own actions in Profile.
            if isSuperAdmin {
                Section {
                    NavigationLink { AdminActionLogView() } label: {
                        ProfileRow(icon: .clock, title: "Action log",
                                   subtitle: "Every admin action: who, what, when")
                    }
                }
            }
            // Last on the page on purpose: it's the last thing to reach for.
            features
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
                    statusLoad = .loaded
                }
            } catch {
                statusLoad = .failed
                self.error = "Couldn't load the feature status."
            }
        }
        .task {
            do {
                for try await items in session.store.listen(Announcement.self, in: FirestorePath.announcements) {
                    announcements = items
                    announcementsLoad = .loaded
                }
            } catch {
                announcementsLoad = .failed
                self.error = "Couldn't load announcements."
            }
        }
        .sheet(isPresented: $showCompose) {
            AdminAnnouncementSheet { title, body, length, important in
                await post(title: title, body: body, length: length, important: important)
            }
        }
        .sheet(item: Binding(get: { pauseTarget.map(PauseTarget.init) }, set: { pauseTarget = $0?.module })) { target in
            AdminPauseSheet(module: target.module, isSuperAdmin: isSuperAdmin) { create, join, reason, note, length, onlyNew, wantsLonger, wantsEveryone in
                await pause(target.module, create: create, join: join, reason: reason, note: note,
                            length: length, onlyNew: onlyNew, wantsLonger: wantsLonger,
                            wantsEveryone: wantsEveryone)
            }
        }
        .alert("Turn \(resumeTarget?.displayName ?? "") back on?", isPresented: Binding(
            get: { resumeTarget != nil }, set: { if !$0 { resumeTarget = nil } })) {
            Button("Turn on") {
                if let module = resumeTarget { Task { await resume(module) } }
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

    // MARK: Groups

    /// Every group, to put one Under review or close it; the super admin can also delete a fake one (people are in Accounts,
    /// reports in Reports, so they aren't repeated here).
    private var groupsSection: some View {
        Section {
            NavigationLink { AdminGroupsView() } label: {
                ProfileRow(icon: .users, title: "Groups",
                           subtitle: isSuperAdmin ? "Review, close or delete a group"
                                                  : "Review or close a group")
            }
        }
    }

    // MARK: Feature status

    private var features: some View {
        Section {
            ForEach(Module.allCases, id: \.self) { module in
                let paused = isOn(module)
                HStack(spacing: Space.s12) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(module.homeTint)
                        .frame(width: 36, height: 36)
                        .overlay { BenahIconView(module.icon, size: 18).foregroundStyle(module.homeText) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(module.displayName)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        if statusLoad == .loading {
                            SkeletonBlock(width: 110, height: 11).padding(.vertical, 2)
                        } else {
                            Text(statusLoad == .failed ? "Couldn't check" : statusText(module))
                                .benahFont(.caption)
                                .foregroundStyle(paused ? Color.benah.danger : Color.benah.textSecondary)
                        }
                        // Super admin: another admin's pause (1 hour at most) can be made longer.
                        if isSuperAdmin, let p = status.pause(module), p.isActive(),
                           p.byId != session.currentUser?.id {
                            AdminExtendPauseMenu(module: module, isRequest: p.asksSuperAdmin)
                                .padding(.top, 4)
                        }
                    }
                    Spacer()
                    if statusLoad == .loading {
                        SkeletonBlock(width: 68, height: 32, cornerRadius: 16)
                    } else {
                        Button(paused ? "Turn on" : "Pause") {
                            error = nil
                            if paused { resumeTarget = module } else { pauseTarget = module }
                        }
                        .benahFont(.labelM)
                        .buttonStyle(.bordered)
                        .tint(paused ? Color.benah.success : Color.benah.danger)
                        .disabled(isWorking)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Last resort: emergency controls")
        } footer: {
            Text("Existing groups and payments keep working.")
        }
    }

    /// Paused right now (an old full pause, or a newer one that hasn't run out).
    private func isOn(_ module: Module) -> Bool {
        status.isPaused(module) || status.pause(module)?.isActive() == true
    }

    /// "Paused: new Jam'iyas · new accounts · until 6:00 PM · by Sarah".
    private func statusText(_ module: Module) -> String {
        if status.isPaused(module) { return "Paused: no new groups or joining" }
        guard let p = status.pause(module), p.isActive() else {
            if let ended = status.pause(module)?.finishedAt(), Date.now.timeIntervalSince(ended) < 24 * 3600 {
                return "Working normally · a pause ended \(ended.formatted(.relative(presentation: .named)))"
            }
            return "Working normally"
        }
        var parts = ["Paused: \(p.whatText(module))", p.onlyNewAccounts ? "new accounts" : "everyone"]
        parts.append(p.until.map { "until \($0.formatted(date: .omitted, time: .shortened))" } ?? "until ended")
        if let by = p.byName { parts.append("by \(by)") }
        return parts.joined(separator: " · ")
    }

    // MARK: Announcements

    private var announcementsSection: some View {
        Section {
            if announcementsLoad == .loading {
                AdminSkeletonRows(count: 1, style: .log)
            } else if active.isEmpty {
                HStack(spacing: Space.s12) {
                    announcementIcon(.bell, color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(announcementsLoad == .failed ? "Couldn't load announcements" : "Nothing showing now")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        if announcementsLoad != .failed {
                            Text("Members see announcements on Home.")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                ForEach(active) { announcementRow($0) }
            }
        } header: {
            // A small button beside the title, not a big one under the card.
            HStack {
                Text("Announcements")
                Spacer()
                Button { showCompose = true } label: {
                    Label("New", systemImage: "plus")
                }
                .buttonStyle(.benah(.primary, size: .small, hasLargeTapArea: true))
                .textCase(nil)
                .disabled(isWorking)
                .accessibilityLabel("New announcement")
            }
            .padding(.bottom, Space.s4)
        } footer: {
            if active.contains(where: { !$0.isImportant && $0.endsAt != nil }) {
                Text("Switching Important on removes the end time: it stays until you end it.")
            }
        }
    }

    /// One that's showing: its icon (amber when Important), the words, End and the Important switch.
    private func announcementRow(_ item: Announcement) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .top, spacing: Space.s12) {
                announcementIcon(item.isImportant ? .alert : .bell,
                                 color: item.isImportant ? Color.benah.warning : Color.benah.brandNavy,
                                 tint: item.isImportant ? Color.benah.warningTint : Color.benah.brandNavyTint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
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
                Spacer(minLength: 0)
                Button("End") { ending = item }
                    .buttonStyle(.benah(.destructive, size: .small))
            }
            Divider()
            Toggle(isOn: Binding(get: { item.isImportant },
                                 set: { isOn in Task { await setImportant(isOn, item) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Important")
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(item.isImportant ? "Members can't close it" : "Members can close it with X")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            .disabled(isWorking)
        }
        .padding(.vertical, Space.s4)
    }

    private func announcementIcon(_ icon: BenahIcon, color: Color, tint: Color) -> some View {
        BenahIconView(icon, size: 18)
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Actions

    private func pause(_ module: Module, create: Bool, join: Bool, reason: PauseReason, note: String,
                       length: PauseLength, onlyNew: Bool, wantsLonger: Bool,
                       wantsEveryone: Bool) async -> Bool {
        guard let service = session.adminService else { return false }
        guard await AdminService.confirmWithFaceID("Pause \(module.displayName)") else {
            error = AdminError.notConfirmed.errorDescription
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.setPause(module, create: create, join: join, reason: reason, note: note,
                                       length: length, isSuperAdmin: isSuperAdmin, onlyNew: onlyNew,
                                       wantsLonger: wantsLonger, wantsEveryone: wantsEveryone)
            done = "\(module.displayName) is paused. Members see why on that tab."
                + (wantsLonger || wantsEveryone ? " The super admin was asked." : "")
            error = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func resume(_ module: Module) async {
        guard let service = session.adminService else { return }
        guard await AdminService.confirmWithFaceID("Turn \(module.displayName) back on") else {
            error = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            if status.isPaused(module) {
                try await service.setPaused(module, false, message: "")   // an old full pause
            } else {
                try await service.endPause(module)
            }
            done = "\(module.displayName) is working again. The bell on the Overview shows any new reports about it."
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func post(title: String, body: String, length: AnnouncementLength, important: Bool) async -> Bool {
        guard let service = session.adminService else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let ends = important ? nil : length.end(from: .now)
            try await service.announce(title: title, body: body, endsAt: ends, important: important)
            done = important ? "Posted as Important. It stays at the top of Home until you end it."
                : "Posted. Members see it at the top of Home"
                + (ends.map { " until \($0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))." } ?? ".")
            error = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func setImportant(_ isOn: Bool, _ item: Announcement) async {
        guard !isWorking, let service = session.adminService,
              let index = announcements.firstIndex(where: { $0.id == item.id }) else { return }
        isWorking = true
        defer { isWorking = false }
        // The switch moves straight away, and goes back if saving fails.
        announcements[index].setImportant(isOn)
        do {
            let saved = try await service.setImportant(isOn, for: item)
            replace(item.id, with: saved)
            done = isOn ? "\"\(item.title)\" is Important now. Members can't close it."
                        : "\"\(item.title)\" isn't Important now. Members can close it with X."
            error = nil
        } catch {
            replace(item.id, with: item)
            self.error = error.localizedDescription
        }
    }

    /// The list can change while saving, so the row is found again by its id.
    private func replace(_ id: String, with item: Announcement) {
        if let index = announcements.firstIndex(where: { $0.id == id }) { announcements[index] = item }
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

private struct PauseTarget: Identifiable {
    let module: Module
    var id: String { module.rawValue }
}

/// Emergency controls: choose what, why, how long; then a confirm step that says exactly
/// what stops and what keeps working, before Face ID.
struct AdminPauseSheet: View {
    let module: Module
    let isSuperAdmin: Bool
    let onPause: (Bool, Bool, PauseReason, String, PauseLength, Bool, Bool, Bool) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var create = true
    @State private var join = true
    @State private var reason: PauseReason = .security
    /// Who is stopped: only accounts newer than 7 days, or everyone (30 Dec, Sarah: its own
    /// choice, set by the reason but changeable).
    @State private var onlyNew = true
    /// A normal admin asks the super admin to make the 1-hour pause longer.
    @State private var wantsLonger = false
    /// A normal admin picked Everyone: new accounts stop now and the super admin is asked.
    private var wantsEveryone: Bool { !isSuperAdmin && !onlyNew }
    @State private var note = ""
    @State private var length: PauseLength = .hour
    @State private var confirming = false
    @State private var isWorking = false
    /// The admin types the feature's name to unlock the red Pause button.
    @State private var typedName = ""

    /// "JAM'IYA": what the admin types (any capitals; the apostrophe is optional).
    private var confirmWord: String { module.displayName.uppercased() }
    private var typedNameMatches: Bool { Self.lettersOnly(typedName) == Self.lettersOnly(confirmWord) }
    static func lettersOnly(_ text: String) -> String { String(text.uppercased().filter(\.isLetter)) }

    /// Lammah has no money: its pauses are mostly for bugs or spam invitations.
    private var joinTitle: String { module == .lammah ? "Joining and invitations" : "Joining (codes and invitations)" }

    var body: some View {
        NavigationStack {
            List {
                if confirming { confirmStep } else { chooseStep }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(confirming ? "Check before pausing" : "Pause \(module.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(confirming ? "Back" : "Cancel") {
                        if confirming { confirming = false; typedName = "" } else { dismiss() }
                    }
                }
            }
        }
    }

    @ViewBuilder private var chooseStep: some View {
        Section {
            // The feature's own colour; both cards the same size (30 Dec, Sarah).
            HStack(spacing: Space.s12) {
                pickCard("New \(module.pluralName)", icon: "plus.circle", detail: "creating groups",
                         isOn: create) { create.toggle() }
                pickCard("Joining", icon: "person.badge.plus",
                         detail: module == .lammah ? "and invitations" : "codes and invitations",
                         isOn: join) { join.toggle() }
            }
            .fixedSize(horizontal: false, vertical: true)
            .adminCardRow()
        } header: {
            Text("What to stop")
        } footer: {
            Text(!create && !join ? "Choose at least one." : "Tap to choose one or both. Existing groups, payments and history keep working.")
        }
        Section {
            ForEach(PauseReason.allCases) { option in
                optionCard(option == .security ? "Security" : "Technical problem",
                           detail: option == .security ? "Scams, fake groups, suspicious activity" : "A bug in the app",
                           icon: option == .security ? "shield.lefthalf.filled" : "wrench.and.screwdriver",
                           color: option == .security ? Color.benah.danger : Color.benah.warning,
                           tint: option == .security ? Color.benah.dangerTint : Color.benah.warningTint,
                           isOn: reason == option) {
                    reason = option
                    onlyNew = option == .security
                }
            }
            NoteField(placeholder: "For members, e.g. \(reason.defaultNote)", text: $note)
        } header: {
            Text("Why")
        }
        Section {
            optionCard("Only new accounts", detail: "Joined Benah in the last 7 days. Older accounts carry on as usual.",
                       icon: "person.crop.circle.badge.clock", color: Color.benah.warning, tint: Color.benah.warningTint,
                       isOn: onlyNew) { onlyNew = true }
            // Stopping everyone is the super admin's call; another admin asks for it (30 Dec).
            optionCard(isSuperAdmin ? "Everyone" : "Everyone (ask the super admin)",
                       detail: isSuperAdmin ? "New and old accounts are all stopped."
                           : "New accounts stop now. The super admin decides about everyone.",
                       icon: "person.3", color: Color.benah.danger, tint: Color.benah.dangerTint,
                       isOn: !onlyNew) { onlyNew = false }
        } header: {
            Text("Who is stopped?")
        } footer: {
            Text(reason == .security ? "Scams usually come from new accounts, so this is the usual choice."
                 : isSuperAdmin ? "A bug affects everyone, so Everyone is the usual choice."
                 : "A bug affects everyone: choose Everyone to ask the super admin.")
        }
        Section {
            ForEach(PauseLength.choices(superAdmin: isSuperAdmin)) { option in
                optionCard(option.title,
                           detail: option.end(from: .now).map { "Ends \($0.formatted(date: .omitted, time: .shortened)), by itself" }
                               ?? "Until you turn it back on",
                           icon: option == .untilEnded ? "lock" : "clock",
                           color: option == .hour ? Color.benah.brandNavy : option == .day ? Color.benah.warning : Color.benah.danger,
                           tint: option == .hour ? Color.benah.brandNavyTint : option == .day ? Color.benah.warningTint : Color.benah.dangerTint,
                           isOn: length == option) { length = option }
            }
            if !isSuperAdmin {
                Button { wantsLonger.toggle() } label: {
                    HStack(spacing: Space.s12) {
                        Image(systemName: wantsLonger ? "checkmark.square.fill" : "square")
                            .font(.title3)
                            .foregroundStyle(wantsLonger ? Color.benah.brandNavy : Color.benah.textTertiary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ask the super admin for longer")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("They see it in Needs you and can make it 1 day or until they end it.")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(wantsLonger ? .isSelected : [])
            }
        } header: {
            Text("How long?")
        } footer: {
            Text(isSuperAdmin ? "You can end it sooner from Manage."
                              : "You can pause for 1 hour. If it needs longer, tick the box.")
        }
        Section {
            Button("Next") { confirming = true }
                .adminActionButton()
                .disabled(!create && !join)
        }
    }

    /// One of several (radio): an icon tile, title and a line under it; outlined when chosen.
    private func optionCard(_ title: String, detail: String, icon: String,
                            color: Color = Color.benah.brandNavy, tint: Color = Color.benah.brandNavyTint,
                            isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                RadioMark(isOn: isOn, color: color)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isOn ? color : tint)
                    .frame(width: 36, height: 36)
                    .overlay { Image(systemName: icon).foregroundStyle(isOn ? Color.benah.textOnBrand : color) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(detail)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.s12)
            .background(isOn ? tint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn ? color : Color.benah.borderDefault, lineWidth: isOn ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .adminCardRow()
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// One or both (a toggle as a card): filled navy icon when it's on.
    private func pickCard(_ title: String, icon: String, detail: String? = nil, isOn: Bool,
                          action: @escaping () -> Void) -> some View {
        // The same shades as the Home cards (30 Dec, Sarah).
        let color = module.homeText
        let tint = module.homeTint
        return Button(action: action) {
            VStack(spacing: Space.s8) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(isOn ? Color.benah.textOnBrand : color)
                    .frame(width: 48, height: 48)
                    .background(isOn ? color : tint, in: Circle())
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                if let detail {
                    Text(detail)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? color : Color.benah.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, Space.s16)
            .background(isOn ? tint : Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn ? color : Color.benah.borderDefault, lineWidth: isOn ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private var confirmStep: some View {
        Section("What will happen") {
            let end = length.end(from: .now)
            AdminIconRow(icon: "pause.circle", label: "Stops", value: stopsText.prefix(1).uppercased() + stopsText.dropFirst(),
                         color: Color.benah.danger, tint: Color.benah.dangerTint)
            let newOnly = onlyNew || !isSuperAdmin
            AdminIconRow(icon: newOnly ? "person.crop.circle.badge.clock" : "person.3", label: "Who",
                         value: newOnly ? "Only new accounts (joined in the last 7 days)" : "Everyone, new and old accounts",
                         color: newOnly ? Color.benah.warning : Color.benah.danger,
                         tint: newOnly ? Color.benah.warningTint : Color.benah.dangerTint)
            AdminIconRow(icon: "clock", label: "Until",
                         value: end.map { $0.formatted(date: .omitted, time: .shortened) } ?? "You turn it back on")
            if wantsLonger || wantsEveryone {
                AdminIconRow(icon: "paperplane", label: "Asked of the super admin",
                             value: wantsLonger && wantsEveryone ? "Make it longer and stop everyone"
                                 : wantsLonger ? "Make it longer" : "Stop everyone, not only new accounts")
            }
            AdminIconRow(icon: "checkmark.circle", label: "Keeps working",
                         value: "Existing groups, payments and history",
                         color: Color.benah.success, tint: Color.benah.successTint)
        }
        Section("Members will see") {
            HStack(alignment: .top, spacing: Space.s12) {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(Color.benah.warning)
                Text(PauseCheck.message(preview, module: module, action: create ? .create : .join))
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textPrimary)
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.benah.warningTint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .adminCardRow()
        }
        Section {
            AdminIconRow(icon: "exclamationmark.bubble", label: "One person", value: "Warn the member")
            AdminIconRow(icon: "person.crop.circle.badge.xmark", label: "One person", value: "Restrict the account",
                         color: Color.benah.danger, tint: Color.benah.dangerTint)
            AdminIconRow(icon: "bell", label: "One group", value: "Remind the host")
            AdminIconRow(icon: "eye", label: "One group", value: "Put the group Under review",
                         color: Color.benah.warning, tint: Color.benah.warningTint)
        } header: {
            Text("Did you try these first?")
        } footer: {
            Text("They're on each report. A pause stops \(module.displayName) for many people, so it's the last step.")
        }
        Section {
            TextField(confirmWord, text: $typedName)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityLabel("Type \(confirmWord) to confirm")
            Button { Task { await go() } } label: {
                if isWorking { ProgressView() } else { Text("Pause \(module.displayName)") }
            }
            .adminActionButton(.destructive)
            .disabled(isWorking || !typedNameMatches)
        } header: {
            Text("Type \(confirmWord) to confirm")
        } footer: {
            Text("Then Face ID. It's saved in the action log with your name.")
        }
    }

    private var stopsText: String {
        switch (create, join) {
        case (true, true): "new \(module.pluralName) and joining"
        case (true, false): "new \(module.pluralName)"
        default: "joining \(module.pluralName)"
        }
    }

    private var preview: ModulePause {
        ModulePause(create: create, join: join, until: length.end(from: .now), reason: reason,
                    note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note,
                    byName: nil, startedAt: .now, onlyNew: onlyNew || !isSuperAdmin)
    }

    private func go() async {
        isWorking = true
        // A normal admin's pause starts for new accounts; Everyone goes to the super admin.
        let ok = await onPause(create, join, reason, note, length, onlyNew || !isSuperAdmin, wantsLonger, wantsEveryone)
        isWorking = false
        if ok { dismiss() }
    }
}

/// A new announcement: what members will see at the top (it changes while typing), then the
/// words, Normal or Important, and how long. The same fields and chips as the member screens.
struct AdminAnnouncementSheet: View {
    let onPost: (String, String, AnnouncementLength, Bool) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var message = ""
    @State private var length: AnnouncementLength = .untilEnded
    @State private var important = false
    @State private var isWorking = false
    /// Posting failed: said here, because Manage is hidden behind this sheet.
    @State private var failed = false

    private var hasTitle: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s24) {
                    preview
                    BenahTextArea(label: "Title", text: $title, placeholder: "e.g. Payments are slow today",
                                  isRequired: true, maxLength: Announcement.longestTitle, singleLine: true)
                    BenahTextArea(label: "Message (optional)", text: $message,
                                  placeholder: "e.g. We're fixing it. Your money is safe.")
                    kindChoice
                    lengthChoice
                    if failed {
                        Label("Couldn't post it. Try again.", systemImage: "exclamationmark.triangle")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.danger)
                    }
                }
                .padding(Space.s20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .tint(Color.benah.brandNavy)
            .navigationTitle("New announcement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isWorking ? "Posting…" : "Post") { Task { await post() } }
                        .disabled(isWorking || !hasTitle)
                }
            }
        }
    }

    // MARK: Pieces

    private var preview: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            label("Members will see")
            AnnouncementCard(title: hasTitle ? title : "Your title", message: message,
                             isImportant: important, onHide: closeButton)
                .opacity(hasTitle ? 1 : 0.6)
                .allowsHitTesting(false) // only a picture: its X does nothing here
        }
    }

    /// Members only get an X on a normal one.
    private var closeButton: (() -> Void)? {
        if important { return nil }
        return {}
    }

    private var kindChoice: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            label("Type")
            HStack(spacing: Space.s12) {
                kindCard("Normal", detail: "Members can close it", icon: .bell,
                         color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint,
                         isOn: !important) { important = false }
                kindCard("Important", detail: "Members can't close it", icon: .alert,
                         color: Color.benah.warning, tint: Color.benah.warningTint,
                         isOn: important) { important = true }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func kindCard(_ title: String, detail: String, icon: BenahIcon, color: Color, tint: Color,
                          isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.s8) {
                HStack {
                    BenahIconView(icon, size: 18)
                        .foregroundStyle(isOn ? Color.benah.textOnBrand : color)
                        .frame(width: 36, height: 36)
                        .background(isOn ? color : tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer()
                    RadioMark(isOn: isOn, color: color)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(detail)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(isOn ? tint : Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn ? color : Color.benah.borderDefault, lineWidth: isOn ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var lengthChoice: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            label("Show for")
            // An important one has no end time, so there is nothing to choose.
            if !important {
                ChipFlow {
                    ForEach(AnnouncementLength.allCases) { option in
                        BenahChip(option.title, isSelected: length == option) { length = option }
                    }
                }
            }
            Text(important || length == .untilEnded ? "It stays until you end it in Manage."
                                                    : "It ends by itself. You can end it sooner in Manage.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .benahFont(.labelM)
            .foregroundStyle(Color.benah.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func post() async {
        isWorking = true
        failed = false
        let posted = await onPost(title, message, length, important)
        isWorking = false
        if posted { dismiss() } else { failed = true }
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
    /// admins/{uid} by id, for the roles in the list of admins (the super admin only).
    @State private var staff: [String: StaffRecord] = [:]
    @State private var isLoading = true
    @State private var error: String?
    /// Only one type of action (nil = all).
    @State private var category: LogCategory?
    /// The day being looked at (nil until the log loads: then the newest day with actions).
    @State private var day: Date?
    /// Words to find in any line: an action, a member's or group's name, an admin.
    @State private var search = ""
    @State private var choosingAdmin = false
    @State private var choosingType = false
    @State private var searchY: CGFloat = .greatestFiniteMagnitude
    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        List {
            Section {
                AdminHeader(overline: isSuperAdmin ? "Every admin action" : "Your admin actions",
                            title: "Action log")
                    .adminListHeaderRow()
            }
            // Search, then Admin and Type, then the days: one block, close together.
            Section {
                AdminSearchRow(text: $search, prompt: "Actions, names or groups", y: $searchY)
                HStack(spacing: Space.s8) {
                    if isSuperAdmin, admins.count > 1 { adminMenu }
                    typeMenu
                    Spacer(minLength: 0)
                }
                .adminCardRow()
                if isLoading {
                    AdminDaysSkeleton().adminCardRow()
                } else if !isSearching, !shown.isEmpty {
                    AdminDayPicker(days: days,
                                   count: { d in shown.filter { Calendar.current.isDate($0.createdAt, inSameDayAs: d) }.count },
                                   selection: Binding(get: { selectedDay }, set: { day = $0 }))
                        .adminCardRow()
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            if isLoading {
                Section { AdminSkeletonRows(count: 6, style: .log) }
            } else if entries.isEmpty, error != nil {
                EmptyView()   // the error above says it
            } else if shown.isEmpty {
                Section {
                    Text(entries.isEmpty ? "Nothing yet. Each restrict, removal, report and announcement is listed here."
                                         : "Nothing of this type.")
                        .foregroundStyle(Color.benah.textSecondary)
                }
            } else {
                if isSearching {
                    // A search looks at every day; the results are grouped by day.
                    if shown.isEmpty {
                        Section { Text("Nothing matches \u{201C}\(search)\u{201D}.").foregroundStyle(Color.benah.textSecondary) }
                    }
                    ForEach(days, id: \.self) { d in
                        Section(AdminDayPicker.title(d)) {
                            ForEach(shown.filter { Calendar.current.isDate($0.createdAt, inSameDayAs: d) }) { logRow($0) }
                        }
                    }
                } else {
                    let picked = selectedDay
                    let onDay = shown.filter { Calendar.current.isDate($0.createdAt, inSameDayAs: picked) }
                    Section {
                        if onDay.isEmpty {
                            Text("No actions on this day.")
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        ForEach(onDay) { logRow($0) }
                    } header: {
                        Text("\(AdminDayPicker.title(picked)) · \(onDay.count) \(onDay.count == 1 ? "action" : "actions")")
                    }
                }
            }
            Section {
            } footer: {
                Text(isSuperAdmin
                     ? "Lines can't be changed or deleted, not even by an admin."
                     : "Only you and the super admin can see these. Lines can't be changed or deleted.")
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: isSuperAdmin) { await load() }
        .sheet(isPresented: $choosingAdmin) { adminSheet }
        .sheet(isPresented: $choosingType) { typeSheet }
        // At the top, and it stays there while the page scrolls.
        .adminStickySearch(text: $search, prompt: "Actions, names or groups", rowY: searchY)
    }

    private var shown: [AdminAction] {
        let words = search.trimmingCharacters(in: .whitespaces)
        return entries.filter { entry in
            (onlyAdminId == nil || entry.adminId == onlyAdminId)
                && (category == nil || LogCategory(entry.kind) == category)
                && (words.isEmpty
                    || [entry.title, AdminActionLogView.line(for: entry), entry.adminName,
                     entry.targetName, entry.personName ?? ""]
                        .contains { $0.localizedCaseInsensitiveContains(words) })
        }
    }

    /// The chosen day, or the newest day that has actions.
    private var selectedDay: Date { day ?? days.first ?? Calendar.current.startOfDay(for: .now) }

    private var days: [Date] { AdminDayPicker.days(of: shown.map(\.createdAt)) }

    private func logRow(_ entry: AdminAction) -> some View {
        let look = LogCategory(entry.kind).look(entry.kind)
        return HStack(alignment: .top, spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(look.tint)
                .frame(width: 36, height: 36)
                .overlay { Image(systemName: look.icon).foregroundStyle(look.color) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    Text(entry.createdAt.formatted(.dateTime.hour().minute()))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textTertiary)
                }
                Text(AdminActionLogView.line(for: entry))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "All admins ▾": opens the list of admins, each with their picture, full name and role.
    private var adminMenu: some View {
        let chosen = admins.first { $0.id == onlyAdminId }
        return Button { choosingAdmin = true } label: {
            menuLabel(icon: chosen == nil ? "person.2" : "person.crop.circle",
                      text: chosen.map { chipName($0.name) } ?? "All admins",
                      color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint, isOn: chosen != nil)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Admin: \(chosen?.name ?? "All admins")")
    }

    /// "All types ▾": opens the types, each with its colour and icon.
    private var typeMenu: some View {
        Button { choosingType = true } label: {
            menuLabel(icon: category?.icon ?? "list.bullet", text: category?.title ?? "All types",
                      color: category?.color ?? Color.benah.brandNavy,
                      tint: category?.tint ?? Color.benah.brandNavyTint, isOn: category != nil)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Type: \(category?.title ?? "All types")")
    }

    private var adminSheet: some View {
        NavigationStack {
            List {
                sheetRow(isOn: onlyAdminId == nil, title: "All admins") {
                    onlyAdminId = nil; choosingAdmin = false
                } icon: {
                    iconTile("person.2", color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint)
                }
                ForEach(admins, id: \.id) { admin in
                    sheetRow(isOn: onlyAdminId == admin.id, title: admin.name, badges: badges(admin.id)) {
                        onlyAdminId = admin.id; choosingAdmin = false
                    } icon: {
                        AvatarView(initials: admin.name.initials)
                    }
                }
            }
            .navigationTitle("Choose an admin")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    /// "Super admin · You", "Admin", "Admin · Deactivated", so the list doesn't look like members.
    /// Only the super admin opens this list, so their own role is known without the records.
    private func badges(_ adminId: String) -> [(text: String, tone: BadgeTone)] {
        let isMe = adminId == session.currentUser?.id
        let record = staff[adminId]
        let isSuper = isMe || record?.isSuperAdmin == true
        var badges: [(text: String, tone: BadgeTone)] = [(isSuper ? "Super admin" : "Admin", .brand)]
        if isMe { badges.append(("You", .neutral)) }
        if record?.isActive == false { badges.append(("Deactivated", .neutral)) }
        return badges
    }

    private var typeSheet: some View {
        NavigationStack {
            List {
                sheetRow(isOn: category == nil, title: "All types") {
                    category = nil; choosingType = false
                } icon: {
                    iconTile("list.bullet", color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint)
                }
                ForEach(LogCategory.types(superAdmin: isSuperAdmin)) { c in
                    sheetRow(isOn: category == c, title: c.title) {
                        category = c; choosingType = false
                    } icon: {
                        iconTile(c.icon, color: c.color, tint: c.tint)
                    }
                }
            }
            .navigationTitle("Type")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    private func iconTile(_ name: String, color: Color, tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(tint)
            .frame(width: 36, height: 36)
            .overlay { Image(systemName: name).foregroundStyle(color) }
    }

    private func sheetRow<Icon: View>(isOn: Bool, title: String, badges: [(text: String, tone: BadgeTone)] = [],
                                      action: @escaping () -> Void,
                                      @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                icon()
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text(title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    if !badges.isEmpty {
                        HStack(spacing: Space.s4) {
                            ForEach(badges, id: \.text) { StatusBadge($0.text, tone: $0.tone) }
                        }
                    }
                }
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.benah.brandNavy)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func menuLabel(icon: String, text: String, color: Color, tint: Color, isOn: Bool) -> some View {
        HStack(spacing: Space.s4) {
            Image(systemName: icon)
            // A little smaller when both buttons don't fit, instead of cutting a long type.
            Text(text).lineLimit(1).minimumScaleFactor(0.75)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
        }
        .benahFont(.labelM)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .foregroundStyle(isOn ? Color.benah.textOnBrand : color)
        .background(isOn ? color : tint, in: Capsule())
    }

    /// "Ghufran", or the full name ("Fatima Ahmed", "Fatima Alrafaei") when two admins share
    /// a first name: their initials can match too, so a letter isn't enough.
    private func chipName(_ name: String) -> String {
        let parts = name.split(separator: " ")
        guard let first = parts.first else { return name }
        let clash = admins.filter { $0.name.split(separator: " ").first == first }.count > 1
        return clash ? name : String(first)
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
        // After the log, so the roles never hold it up. Without them everyone else says "Admin".
        if isSuperAdmin, let records = try? await session.store.list(StaffRecord.self, in: FirestorePath.admins) {
            staff = Dictionary(records.compactMap { r in r.id.map { ($0, r) } }, uniquingKeysWith: { a, _ in a })
        }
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

/// The action log's kinds, each with a colour, so it's easy to scan.
enum LogCategory: String, CaseIterable, Identifiable {
    case people, reports, groups, app, admins
    var id: String { rawValue }

    /// The types this admin can have. "Admins" is deactivating and reactivating another admin,
    /// which only the super admin can do, so for anyone else it would always be empty.
    static func types(superAdmin: Bool) -> [LogCategory] {
        allCases.filter { superAdmin || $0 != .admins }
    }

    init(_ kind: AdminAction.Kind) {
        switch kind {
        case .restrict, .unrestrict, .warn: self = .people
        case .resolveReport, .decideAppeal, .answerQuestion, .remindHost, .decidePayment: self = .reports
        case .removeMember, .closeGroup, .deleteGroup, .startReview, .endReview: self = .groups
        case .pauseFeature, .resumeFeature, .announce, .endAnnouncement, .markImportant, .unmarkImportant: self = .app
        case .deactivateAdmin, .reactivateAdmin: self = .admins
        }
    }

    var title: String {
        switch self {
        case .people: "People"
        case .reports: "Reports & questions"
        case .groups: "Groups"
        case .app: "Announcements & pauses"
        case .admins: "Admins"
        }
    }
    var icon: String {
        switch self {
        case .people: "person"
        case .reports: "flag"
        case .groups: "person.3"
        case .app: "megaphone"
        case .admins: "person.badge.key"
        }
    }
    var color: Color {
        switch self {
        case .people: Color.benah.danger
        case .reports: Color.benah.success
        case .groups: Color.benah.info
        case .app: Color.benah.warning
        case .admins: Color.benah.jamiya
        }
    }
    var tint: Color {
        switch self {
        case .people: Color.benah.dangerTint
        case .reports: Color.benah.successTint
        case .groups: Color.benah.infoTint
        case .app: Color.benah.warningTint
        case .admins: Color.benah.jamiyaTint
        }
    }

    /// The row's icon: the action's own (a warning is yellow, lifting a restriction green).
    func look(_ kind: AdminAction.Kind) -> (icon: String, color: Color, tint: Color) {
        switch kind {
        case .restrict: ("nosign", Color.benah.danger, Color.benah.dangerTint)
        case .unrestrict: ("checkmark.circle", Color.benah.success, Color.benah.successTint)
        case .warn: ("exclamationmark.triangle", Color.benah.warning, Color.benah.warningTint)
        case .resolveReport: ("checkmark.seal", Color.benah.success, Color.benah.successTint)
        case .decideAppeal: ("arrow.uturn.backward.circle", Color.benah.success, Color.benah.successTint)
        case .answerQuestion: ("bubble.left", Color.benah.success, Color.benah.successTint)
        case .remindHost: ("bell", Color.benah.success, Color.benah.successTint)
        case .decidePayment: ("banknote", Color.benah.success, Color.benah.successTint)
        case .removeMember: ("person.fill.xmark", Color.benah.warning, Color.benah.warningTint)
        case .closeGroup: ("lock", Color.benah.info, Color.benah.infoTint)
        case .deleteGroup: ("trash", Color.benah.danger, Color.benah.dangerTint)
        case .startReview, .endReview: ("checkmark.shield", Color.benah.info, Color.benah.infoTint)
        case .pauseFeature: ("pause.circle", Color.benah.warning, Color.benah.warningTint)
        case .resumeFeature: ("play.circle", Color.benah.success, Color.benah.successTint)
        case .announce, .endAnnouncement, .markImportant, .unmarkImportant:
            ("megaphone", Color.benah.warning, Color.benah.warningTint)
        case .deactivateAdmin, .reactivateAdmin: ("person.badge.key", Color.benah.jamiya, Color.benah.jamiyaTint)
        }
    }
}
