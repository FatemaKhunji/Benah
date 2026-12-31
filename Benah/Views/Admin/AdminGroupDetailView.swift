// AdminGroupDetailView.swift
// Task X3 (Sarah Aljannusani): one group, as an administrator sees it.
//
//   Host, money and progress, members (turn, paid or not)
//   Admin actions: Remove a member · Close group
//   Delete group (fake or test groups): only the super admin, with a written reason
//
// Every action asks for Face ID, notifies the people affected and is saved in the
// action log (AdminService).

import SwiftUI

struct AdminGroupDetailView: View {
    let group: AdminGroup
    /// Names for the host and members (the Groups list already loaded everyone).
    var people: [String: AppUser] = [:]
    /// Off when opened from a report: the report page has what to do, so this page only
    /// explains the group (no repeated controls).
    var showsControls = true

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @State private var model: AdminGroupDetailViewModel?
    @State private var names: [String: AppUser] = [:]
    @State private var showRemove = false
    @State private var confirmClose = false
    @State private var showDelete = false
    /// Deleted: this page closes once the Delete sheet is gone.
    @State private var wasDeleted = false
    @State private var note = ""
    @State private var isWorking = false
    @State private var error: String?
    @State private var done: String?
    /// Under review: nobody new can join while an admin looks at it.
    @State private var review: GroupReview?
    /// Until we know whether it's under review, there's no "Put under review" button.
    @State private var reviewChecked = false
    /// Members' names are still being read (only when the page was opened without them).
    @State private var isLoadingNames = true

    private var current: AdminGroup { model?.group ?? group }

    var body: some View {
        List {
            header
            details
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            if let done {
                Label(done, systemImage: "checkmark.circle")
                    .foregroundStyle(Color.benah.success)
            }
            members
            // What goes on in the group (read only), so a review means something.
            AdminGroupActivitySection(group: current, reviewStarted: review?.createdAt,
                                      isLoadingNames: (current.memberIds + [current.hostId]).contains { isLoadingName($0) }) { self.name($0) }
            if showsControls { actions }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        // Room under the round back button (30 Dec, Sarah).
        .contentMargins(.top, Space.s16, for: .scrollContent)
        .navigationTitle("")   // the header card shows which group, like the member pages
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model?.reload() }
        .task {
            if model == nil {
                names = people
                model = AdminGroupDetailViewModel(store: session.store, group: group)
            }
            await loadMissingNames()
            if !Task.isCancelled { isLoadingNames = false }
        }
        .task(id: group.id) {
            do {
                for try await item in session.store.listen(GroupReview.self, at: FirestorePath.groupReview(group.id)) {
                    review = item
                    reviewChecked = true
                }
            } catch { reviewChecked = true }
        }
        .sheet(isPresented: $showRemove) {
            AdminRemoveMemberSheet(group: current, names: names) { userId, note in
                await removeMember(userId, note: note)
            }
        }
        .alert("Close \(current.name)?", isPresented: $confirmClose) {
            TextField("Reason (optional)", text: $note)
            Button("Close group", role: .destructive) { Task { await close() } }
            Button("Cancel", role: .cancel) { note = "" }
        } message: {
            if let date = current.upcomingLammahDate {
                // 29 Dec (Sarah): a confirmed Lammah is a real plan, so say what closing does.
                Text("This Lammah is on \(date.formatted(.dateTime.weekday(.wide).day().month(.wide))). Closing it cancels the gathering, and everyone in it is told it's cancelled.")
            } else {
                Text("It ends for everyone and stays in their history. Everyone in it is told.")
            }
        }
        .sheet(isPresented: $showDelete, onDismiss: { if wasDeleted { dismiss() } }) {
            AdminDeleteGroupSheet(group: current) { reason in await delete(reason) }
        }
    }

    // MARK: Sections

    private var header: some View {
        Section {
            HStack(spacing: Space.s12) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(current.module.homeTint)
                    .frame(width: 52, height: 52)
                    .overlay { BenahIconView(current.module.icon, size: 24).foregroundStyle(current.module.homeText) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(current.name)
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text("\(current.module.displayName) · created \(current.createdAt.formatted(.dateTime.day().month(.abbreviated).year()))")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                StatusBadge(current.phase.title(for: current.module),
                            tone: current.isFinished ? .neutral : current.module.badgeTone)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// The group's numbers as tiles, two per row, instead of a list of text.
    private var details: some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s12), GridItem(.flexible(), spacing: Space.s12)],
                      spacing: Space.s12) {
                ForEach(detailTiles, id: \.label) { tile in
                    AdminInfoTile(icon: tile.icon, label: tile.label, value: tile.value,
                                  color: tile.color ?? current.module.homeText, tint: tile.tint ?? current.module.homeTint,
                                  isLoading: tile.isLoading)
                }
            }
            .adminCardRow()
        }
    }

    private struct DetailTile {
        let icon: BenahIcon
        let label: String
        let value: String
        var color: Color? = nil
        var tint: Color? = nil
        var isLoading = false
    }

    private var detailTiles: [DetailTile] {
        var tiles = [DetailTile(icon: .user, label: "Host", value: name(current.hostId),
                                color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint,
                                isLoading: isLoadingName(current.hostId))]
        switch current.source {
        case .jamiya(let j):
            tiles.append(DetailTile(icon: .banknote, label: "Monthly amount", value: j.monthlyContribution.formatted()))
            tiles.append(DetailTile(icon: .users, label: "Members", value: "\(j.memberIds.count) of \(j.memberCount)"))
            if j.status == .active {
                tiles.append(DetailTile(icon: .refresh, label: "Round", value: "\(j.currentRound) of \(j.memberCount)"))
                let paid = j.roundProgress
                tiles.append(DetailTile(icon: .check, label: "Paid this round (not the receiver)", value: "\(paid.done) of \(paid.total)",
                                        color: paid.done == paid.total ? Color.benah.success : Color.benah.warning,
                                        tint: paid.done == paid.total ? Color.benah.successTint : Color.benah.warningTint))
            }
            tiles.append(DetailTile(icon: .link, label: "Join code", value: j.joinCode))
        case .lammah(let l):
            tiles.append(DetailTile(icon: .users, label: "People", value: "\(l.participantIds.count)"))
            tiles.append(DetailTile(icon: .calendar, label: "Date",
                                    value: l.confirmedDate?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? "Not chosen yet"))
            if let venue = l.confirmedVenue { tiles.append(DetailTile(icon: .pin, label: "Place", value: venue.name)) }
        case .qattah(let q):
            tiles.append(DetailTile(icon: .receipt, label: "Type", value: q.kind.rawValue.capitalized))
            if let target = q.target, q.kind == .target {
                tiles.append(DetailTile(icon: .target, label: "Target", value: target.formatted()))
            } else {
                tiles.append(DetailTile(icon: .banknote, label: "Total", value: q.total.formatted()))
            }
            tiles.append(DetailTile(icon: .check, label: "Collected", value: q.collected.formatted(),
                                    color: Color.benah.success, tint: Color.benah.successTint))
        }
        return tiles
    }

    private var members: some View {
        Section("Members · \(current.memberIds.count)") {
            ForEach(current.memberIds, id: \.self) { userId in
                if isLoadingName(userId) {
                    AdminSkeletonRows(count: 1, style: .person)
                } else {
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: name(userId).initials)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name(userId))
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text(AdminGroupDetailViewModel.memberDetail(userId, in: current))
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer(minLength: Space.s8)
                        if let badge = AdminGroupDetailViewModel.memberBadge(userId, in: current) {
                            StatusBadge(badge.text, tone: badge.tone)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if model?.isDeleted == true {
            Section { Text("This group was deleted.").foregroundStyle(Color.benah.textSecondary) }
        } else {
            Section {
                if let summary = current.manageSummary(superAdmin: isSuperAdmin) {
                    Label {
                        Text(summary)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textPrimary)
                    } icon: {
                        BenahIconView(.info, size: 16).foregroundStyle(Color.benah.info)
                    }
                    .padding(Space.s12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.benah.infoTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .adminCardRow()
                }
                // Only while someone new could get in (or to end a review that's still on).
                if !reviewChecked, current.takesNewPeople {
                    AdminCardSkeleton().adminCardRow()
                } else if review != nil || current.takesNewPeople {
                    Button { Task { await toggleReview() } } label: {
                        AdminControlCard(title: review == nil ? "Put under review" : "End the review",
                                         detail: review.map { "Under review since \($0.createdAt.formatted(.dateTime.day().month(.abbreviated))).\(current.takesNewPeople ? " People can join again after." : "")" }
                                            ?? current.reviewEffect,
                                         icon: .shield, color: Color.benah.info, tint: Color.benah.infoTint,
                                         isWorking: isWorking)
                    }
                    .buttonStyle(.plain)
                    .adminCardRow()
                    .disabled(isWorking)
                }

                Button { error = nil; showRemove = true } label: {
                    AdminControlCard(title: "Remove a member",
                                     detail: current.removeBlockedReason ?? "Choose who. They and the host are told.",
                                     icon: .minus, color: Color.benah.warning, tint: Color.benah.warningTint,
                                     isEnabled: current.canRemoveMembers)
                }
                .buttonStyle(.plain)
                .adminCardRow()
                .disabled(isWorking || !current.canRemoveMembers)

                Button { note = ""; confirmClose = true } label: {
                    AdminControlCard(title: "Close group",
                                     detail: current.closeBlockedReason ?? "Ends it for everyone. Kept for history.",
                                     icon: .lock, color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint,
                                     isEnabled: current.canClose)
                }
                .buttonStyle(.plain)
                .adminCardRow()
                .disabled(isWorking || !current.canClose)

                if isSuperAdmin {
                    Button { error = nil; showDelete = true } label: {
                        AdminControlCard(title: "Delete group",
                                         detail: current.deleteBlockedReason ?? "Only for fake or test groups. Can't be undone.",
                                         icon: .trash, color: Color.benah.danger, tint: Color.benah.dangerTint,
                                         isEnabled: current.canDelete)
                    }
                    .buttonStyle(.plain)
                    .adminCardRow()
                    .disabled(isWorking || !current.canDelete)
                }
            } header: {
                Text("Group controls")
            } footer: {
                Text("Each action asks for Face ID and is saved in the action log.")
            }
        }
    }

    private func name(_ userId: String) -> String {
        (names[userId] ?? people[userId])?.fullName ?? "Someone who left Benah"
    }

    /// Not read yet: a grey row, not "Someone who left Benah".
    private func isLoadingName(_ userId: String) -> Bool {
        isLoadingNames && names[userId] == nil && people[userId] == nil
    }

    /// Opened from a person's page, only that person is known: read the others one by one.
    private func loadMissingNames() async {
        for id in Set(current.memberIds + [current.hostId]) where names[id] == nil {
            if let user = try? await session.store.get(AppUser.self, at: FirestorePath.user(id)) {
                names[id] = user
            }
        }
    }

    // MARK: Actions

    /// Face ID, then the action, then the saved group.
    private func run(_ reason: String, success: String, _ action: (AdminService) async throws -> Void) async -> Bool {
        guard let service = session.adminService else { return false }
        guard await AdminService.confirmWithFaceID(reason) else {
            error = AdminError.notConfirmed.errorDescription
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await action(service)
            await model?.reload()
            error = nil
            done = success
            return true
        } catch {
            self.error = error.localizedDescription
            done = nil
            return false
        }
    }

    private func removeMember(_ userId: String, note: String) async -> Bool {
        let person = name(userId)
        let group = current
        return await run("Remove \(person) from \(group.name)", success: "\(person) was removed.") { service in
            try await service.removeMember(userId, name: person, from: group, note: note)
        }
    }

    private func toggleReview() async {
        let group = current
        if review == nil {
            _ = await run("Put \(group.name) under review", success: "Under review. The members were told.") { service in
                try await service.startReview(of: group)
            }
        } else {
            _ = await run("End the review of \(group.name)", success: AdminGroupReviewView.endedText(group)) { service in
                try await service.endReview(of: group)
            }
        }
    }

    private func close() async {
        let group = current, reason = note
        _ = await run("Close \(group.name)", success: "The group was closed.") { service in
            try await service.close(group, note: reason)
        }
        note = ""
    }

    private func delete(_ reason: String) async {
        let group = current
        wasDeleted = await run("Delete \(group.name)", success: "The group was deleted.") { service in
            try await service.delete(group, note: reason)
        }
    }
}

// MARK: - Delete a group

/// The super admin writes why first: Delete stays grey until then. The reason is saved in the
/// action log and members never see it.
struct AdminDeleteGroupSheet: View {
    let group: AdminGroup
    /// Runs the delete; the sheet then closes and the page shows the result.
    let onConfirm: (String) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var isWorking = false

    private var canDelete: Bool { AdminService.clean(reason) != nil }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NoteField(placeholder: "e.g. Fake group with an offensive name", text: $reason,
                              color: Color.benah.danger, tint: Color.benah.dangerTint)
                } header: {
                    Text("Why are you deleting \(group.name)?")
                } footer: {
                    Text("It disappears for everyone and can't be undone. Your reason is saved in the action log. Members don't see it.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(group.module == .lammah ? "Delete Lammah" : "Delete group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isWorking)
                }
            }
            .interactiveDismissDisabled(isWorking)
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task {
                        isWorking = true
                        await onConfirm(reason)
                        isWorking = false
                        dismiss()
                    }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Delete") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(!canDelete || isWorking)
                .padding(Space.s20)
                .background(.bar)
            }
        }
    }
}

// MARK: - Remove a member

struct AdminRemoveMemberSheet: View {
    let group: AdminGroup
    let names: [String: AppUser]
    /// Runs the removal; the sheet then closes and the group page shows the result.
    let onConfirm: (String, String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var chosen: String?
    @State private var note = ""
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(group.removableIds, id: \.self) { userId in
                        Button { chosen = userId } label: {
                            HStack(spacing: Space.s12) {
                                RadioMark(isOn: chosen == userId)
                                AvatarView(initials: (names[userId]?.fullName ?? "?").initials)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(names[userId]?.fullName ?? "Someone who left Benah")
                                        .benahFont(.bodyMStrong)
                                        .foregroundStyle(Color.benah.textPrimary)
                                    Text(AdminGroupDetailViewModel.memberDetail(userId, in: group))
                                        .benahFont(.caption)
                                        .foregroundStyle(Color.benah.textSecondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen == userId ? .isSelected : [])
                    }
                } header: {
                    Text("Who")
                } footer: {
                    Text(group.module == .jamiya
                         ? "Only people who can be removed are listed (never the host). Their spot becomes free, so someone else can join before the Jam'iya starts."
                         : "Only people who can be removed are listed: never the host, and in a Qattah nobody who paid or still owes money.")
                }

                Section("Reason (optional)") {
                    NoteField(placeholder: "e.g. Joined with a fake name", text: $note,
                              color: Color.benah.danger, tint: Color.benah.dangerTint)
                    AdminReasonMenu(note: $note, reasons: AdminNoteTemplates.removeMember)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Remove a member")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard let chosen else { return }
                    Task {
                        isWorking = true
                        _ = await onConfirm(chosen, note)
                        isWorking = false
                        dismiss()   // the group page shows what happened
                    }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Remove") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(chosen == nil || isWorking)
                .padding(Space.s20)
                .background(.bar)
            }
        }
    }
}
