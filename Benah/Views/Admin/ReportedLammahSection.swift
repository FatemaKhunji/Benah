// ReportedLammahSection.swift
// "The Lammah" in AdminReportDetailView: what the admin who took the report can do about it.
//
//   Remove the reported person (or choose who, when the report is about the Lammah itself)
//   Cancel the Lammah · Delete it (fake or test ones): only the super admin, with a written reason
//
// The report stays open afterwards, so the admin can still warn or restrict someone.

import SwiftUI

struct ReportedLammahSection: View {
    let report: Report
    @Binding var group: AdminGroup?
    @Binding var groupGone: Bool
    let members: [AppUser]

    @Environment(AppSession.self) private var session
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @State private var asksRemove = false
    @State private var choosesWho = false
    @State private var asksCancel = false
    @State private var asksDelete = false
    /// Deleted: this section goes away once the Delete sheet is gone.
    @State private var wasDeleted = false
    @State private var reason = ""
    @State private var isWorking = false
    @State private var problem: String?
    @State private var done: String?

    private var names: [String: AppUser] { Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    private var aboutName: String { report.aboutName ?? "This person" }

    var body: some View {
        if let group, case .lammah(let lammah) = group.source {
            Section {
                if group.isFinished {
                    quiet("This Lammah is finished or cancelled, so nothing in it can be changed.")
                } else {
                    removeCard(group)
                    card("Cancel this Lammah", detail: group.closeBlockedReason ?? "It ends for everyone and stays in their history. They're told.",
                         icon: .lock, color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint,
                         isEnabled: group.canClose) { asksCancel = true }
                    .alert("Cancel \(group.name)?", isPresented: $asksCancel) {
                        TextField("Reason (optional)", text: $reason)
                        Button("Cancel the Lammah", role: .destructive) { Task { await cancel() } }
                        Button("Keep it", role: .cancel) {}
                    } message: {
                        Text("It ends for everyone and stays in their history. Everyone in it is told. You can't undo this.")
                    }
                }
                if isSuperAdmin {
                    card("Delete this Lammah", detail: group.deleteBlockedReason ?? "Only for fake or test ones. Can't be undone.",
                         icon: .trash, color: Color.benah.danger, tint: Color.benah.dangerTint,
                         isEnabled: group.canDelete) { asksDelete = true }
                    .sheet(isPresented: $asksDelete, onDismiss: {
                        guard wasDeleted else { return }
                        self.group = nil
                        groupGone = true
                    }) {
                        AdminDeleteGroupSheet(group: group) { reason in await delete(reason) }
                    }
                }
                if let problem { quiet(problem, color: Color.benah.danger) }
                if let done { quiet(done, color: Color.benah.success) }
            } header: {
                Text("The Lammah")
            } footer: {
                Text(group.isFinished && !isSuperAdmin ? "Choose below what should happen, to close the report."
                     : lammah.linkedQattahId == nil
                     ? "Each one asks for Face ID and is saved in the action log. Then choose below what should happen, to close the report."
                     : "Its costs are in a separate Qattah, which this doesn't change. Each one asks for Face ID and is saved in the action log.")
            }
        }
    }

    /// The person the report names, or a list to choose from when it names nobody.
    @ViewBuilder private func removeCard(_ group: AdminGroup) -> some View {
        if let id = report.aboutUserId {
            let blocked = group.removeBlockedReason
                ?? (id == group.hostId ? "They host this Lammah, so they can't be removed. You can cancel it instead."
                    : group.memberIds.contains(id) ? nil : "They aren't in this Lammah any more.")
            card("Remove \(aboutName)", detail: blocked ?? "They and the host are told.",
                 icon: .minus, color: Color.benah.warning, tint: Color.benah.warningTint,
                 isEnabled: blocked == nil) { asksRemove = true }
            .alert("Remove \(aboutName)?", isPresented: $asksRemove) {
                TextField("Reason (optional)", text: $reason)
                Button("Remove", role: .destructive) {
                    if let id = report.aboutUserId { Task { _ = await remove(id, note: reason) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Their answers and votes go too. They and the host are told, with your reason if you write one.")
            }
        } else {
            card("Remove a member", detail: group.removeBlockedReason ?? "Choose who. They and the host are told.",
                 icon: .minus, color: Color.benah.warning, tint: Color.benah.warningTint,
                 isEnabled: group.canRemoveMembers) { choosesWho = true }
            .sheet(isPresented: $choosesWho) {
                AdminRemoveMemberSheet(group: group, names: names) { userId, note in await remove(userId, note: note) }
            }
        }
    }

    private func card(_ title: String, detail: String, icon: BenahIcon, color: Color, tint: Color,
                      isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button { reason = ""; problem = nil; action() } label: {
            AdminControlCard(title: title, detail: detail, icon: icon, color: color, tint: tint, isEnabled: isEnabled)
        }
        .buttonStyle(.plain)
        .adminCardRow()
        .disabled(isWorking || !isEnabled)
    }

    private func quiet(_ text: String, color: Color = Color.benah.textSecondary) -> some View {
        Text(text).foregroundStyle(color)
    }

    // MARK: Actions

    private func remove(_ userId: String, note: String) async -> Bool {
        let person = names[userId]?.fullName ?? aboutName
        return await run("Remove \(person)", success: "\(person) was removed.") { service, group in
            try await service.removeMember(userId, name: person, from: group, note: note)
        }
    }

    private func cancel() async {
        _ = await run("Cancel this Lammah", success: "The Lammah was cancelled.") { service, group in
            try await service.close(group, note: reason)
        }
    }

    private func delete(_ reason: String) async {
        wasDeleted = await run("Delete this Lammah", success: "The Lammah was deleted.") { service, group in
            try await service.delete(group, note: reason, keeping: report.id)
        }
    }

    /// Face ID, then the action on the newest copy, then the saved Lammah.
    private func run(_ title: String, success: String,
                     _ action: (AdminService, AdminGroup) async throws -> Void) async -> Bool {
        guard let service = session.adminService else { return false }
        guard await AdminService.confirmWithFaceID(title) else {
            problem = AdminError.notConfirmed.errorDescription
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            guard let latest = await service.group(for: report) else {
                throw AdminError.blocked("Couldn't open this Lammah. It may have been deleted.")
            }
            try await action(service, latest)
            if let saved = await service.group(for: report) { group = saved }
            problem = nil
            done = success
            return true
        } catch {
            problem = (error as? AdminError)?.errorDescription ?? "Couldn't save it. Try again."
            done = nil
            return false
        }
    }
}
