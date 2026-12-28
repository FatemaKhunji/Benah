// AdminGroupDetailView.swift
// Task X3 (Sarah Aljannusani): one group, as an administrator sees it.
//
//   Host, money and progress, members (turn, paid or not)
//   Admin actions: Remove a member · Close group · Delete group (fake or test groups)
//
// Every action asks for Face ID, notifies the people affected and is saved in the
// action log (AdminService).

import SwiftUI

struct AdminGroupDetailView: View {
    let group: AdminGroup
    /// Names for the host and members (the Groups list already loaded everyone).
    var people: [String: AppUser] = [:]

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var model: AdminGroupDetailViewModel?
    @State private var names: [String: AppUser] = [:]
    @State private var showRemove = false
    @State private var confirmClose = false
    @State private var confirmDelete = false
    @State private var note = ""
    @State private var isWorking = false
    @State private var error: String?
    @State private var done: String?
    /// Under review: nobody new can join while an admin looks at it (running groups too).
    @State private var review: GroupReview?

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
            AdminGroupActivitySection(group: current, reviewStarted: review?.createdAt) { self.name($0) }
            actions
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("")   // the header card shows which group, like the member pages
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model?.reload() }
        .task {
            guard model == nil else { return }
            names = people
            let model = AdminGroupDetailViewModel(store: session.store, group: group)
            self.model = model
            await loadMissingNames()
        }
        .task(id: group.id) {
            do {
                for try await item in session.store.listen(GroupReview.self, at: FirestorePath.groupReview(group.id)) {
                    review = item
                }
            } catch {}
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
            Text("It ends for everyone and stays in their history. Everyone in it is told.")
        }
        .alert("Delete \(current.name)?", isPresented: $confirmDelete) {
            TextField("Reason (optional)", text: $note)
            Button("Delete", role: .destructive) { Task { await delete() } }
            Button("Cancel", role: .cancel) { note = "" }
        } message: {
            Text("Only for fake or test groups. It disappears for everyone and can't be undone.")
        }
    }

    // MARK: Sections

    private var header: some View {
        Section {
            HStack(spacing: Space.s12) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(current.module.tint)
                    .frame(width: 52, height: 52)
                    .overlay { BenahIconView(current.module.icon, size: 24).foregroundStyle(current.module.color) }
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

    private var details: some View {
        Section {
            LabeledContent("Host", value: name(current.hostId))
            switch current.source {
            case .jamiya(let j):
                LabeledContent("Monthly amount", value: j.monthlyContribution.formatted())
                LabeledContent("Members", value: "\(j.memberIds.count) of \(j.memberCount)")
                if j.status == .active {
                    LabeledContent("Round", value: "\(j.currentRound) of \(j.memberCount)")
                    LabeledContent("Paid this round",
                                   value: "\(j.roundProgress.done) of \(j.roundProgress.total)")
                }
                LabeledContent("Join code", value: j.joinCode)
            case .lammah(let l):
                LabeledContent("People", value: "\(l.participantIds.count)")
                LabeledContent("Date", value: l.confirmedDate?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? "Not chosen yet")
                if let venue = l.confirmedVenue { LabeledContent("Place", value: venue.name) }
            case .qattah(let q):
                LabeledContent("Type", value: q.kind.rawValue.capitalized)
                if let target = q.target, q.kind == .target {
                    LabeledContent("Target", value: target.formatted())
                } else {
                    LabeledContent("Total", value: q.total.formatted())
                }
                LabeledContent("Collected", value: q.collected.formatted())
            }
        }
        .benahFont(.bodyM)
    }

    private var members: some View {
        Section("Members · \(current.memberIds.count)") {
            ForEach(current.memberIds, id: \.self) { userId in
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
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if model?.isDeleted == true {
            Section { Text("This group was deleted.").foregroundStyle(Color.benah.textSecondary) }
        } else {
            Section {
                Label {
                    Text(current.manageSummary)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                } icon: {
                    BenahIconView(.info, size: 16).foregroundStyle(Color.benah.brandNavy)
                }
                // Works on running groups too: it doesn't touch members, turns or payments.
                Button { Task { await toggleReview() } } label: {
                    actionRow(review == nil ? "Put under review" : "End the review",
                              detail: review.map { "Under review since \($0.createdAt.formatted(.dateTime.day().month(.abbreviated))). People can join again after." }
                                ?? "Nobody new can join while you look at it. Members see a banner; payments carry on.",
                              icon: .shield)
                }
                .disabled(isWorking)

                Button { error = nil; showRemove = true } label: {
                    actionRow("Remove a member",
                              detail: current.removeBlockedReason ?? "Choose who. They and the host are told.",
                              icon: .minus)
                }
                .disabled(isWorking || !current.canRemoveMembers)

                Button { note = ""; confirmClose = true } label: {
                    actionRow("Close group",
                              detail: current.closeBlockedReason ?? "Ends it for everyone. Kept for history.",
                              icon: .lock)
                }
                .disabled(isWorking || !current.canClose)

                Button(role: .destructive) { note = ""; confirmDelete = true } label: {
                    actionRow("Delete group",
                              detail: current.deleteBlockedReason ?? "Only for fake or test groups. Can't be undone.",
                              icon: .trash)
                }
                .disabled(isWorking || !current.canDelete)
            } header: {
                Text("Group controls")
            } footer: {
                Text("Each action asks for Face ID and is saved in the action log.")
            }
        }
    }

    private func actionRow(_ title: String, detail: String, icon: BenahIcon) -> some View {
        HStack(spacing: Space.s12) {
            BenahIconView(icon, size: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).benahFont(.bodyMStrong)
                Text(detail)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer()
            if isWorking { ProgressView() }
        }
    }

    private func name(_ userId: String) -> String {
        names[userId]?.fullName ?? "Someone who left Benah"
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
            _ = await run("End the review of \(group.name)", success: "The review ended. People can join again.") { service in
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

    private func delete() async {
        let group = current, reason = note
        let deleted = await run("Delete \(group.name)", success: "The group was deleted.") { service in
            try await service.delete(group, note: reason)
        }
        note = ""
        if deleted { dismiss() }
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
                                if chosen == userId {
                                    BenahIconView(.check, size: 16).foregroundStyle(Color.benah.brandNavy)
                                }
                            }
                        }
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
                    TextField("e.g. Joined with a fake name", text: $note, axis: .vertical)
                        .lineLimit(2...4)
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
