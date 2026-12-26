// AdminGroupsViewModel.swift
// Task X3 (Sarah Aljannusani): every Jam'iya, Lammah and Qattah on Benah, for the
// administrator (opened from the Overview numbers). Members only ever see their own groups;
// the rules let admins list them all (isAdmin()).

import Foundation
import Observation

@Observable @MainActor
final class AdminGroupsViewModel {
    private let store: DataStore
    private(set) var groups: [AdminGroup] = []
    /// Everyone, by id, for host and member names.
    private(set) var people: [String: AppUser] = [:]
    /// Open reports per group id.
    private(set) var openReports: [String: Int] = [:]
    private(set) var isLoading = true
    private(set) var error: String?

    init(store: DataStore) {
        self.store = store
    }

    func load() async {
        do {
            async let jamiyas = try await store.list(Jamiya.self, in: FirestorePath.jamiyas)
            async let lammahs = try await store.list(Lammah.self, in: FirestorePath.lammahs)
            async let qattahs = try await store.list(Qattah.self, in: FirestorePath.qattahs)
            async let users = try await store.list(AppUser.self, in: FirestorePath.users)
            async let reports = try await store.list(Report.self, in: FirestorePath.reports,
                                           whereField: "status", equals: Report.Status.open.rawValue)
            let all = try await jamiyas.map { AdminGroup(source: .jamiya($0)) }
                + lammahs.map { AdminGroup(source: .lammah($0)) }
                + qattahs.map { AdminGroup(source: .qattah($0)) }
            groups = all.sorted { $0.createdAt > $1.createdAt }
            people = Dictionary(try await users.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            openReports = Self.reportCounts(try await reports)
            error = nil
        } catch {
            self.error = "Couldn't load groups. Pull down to try again."
        }
        isLoading = false
    }

    func name(of userId: String) -> String {
        people[userId]?.fullName ?? "Someone who left Benah"
    }

    func count(_ module: Module, phase: GroupPhase? = nil) -> Int {
        Self.filtered(groups, module: module, phase: phase, search: "", names: [:]).count
    }

    func shown(_ module: Module, phase: GroupPhase?, search: String) -> [AdminGroup] {
        Self.filtered(groups, module: module, phase: phase, search: search,
                      names: people.mapValues(\.fullName))
    }

    // MARK: Pure helpers (unit tested)

    /// One feature, optionally one phase, matching the group's name or its host's name.
    nonisolated static func filtered(_ groups: [AdminGroup], module: Module, phase: GroupPhase?,
                                     search: String, names: [String: String]) -> [AdminGroup] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return groups.filter { group in
            group.module == module
                && (phase == nil || group.phase == phase)
                && (query.isEmpty
                    || group.name.lowercased().contains(query)
                    || (names[group.hostId]?.lowercased().contains(query) ?? false))
        }
    }

    nonisolated static func reportCounts(_ reports: [Report]) -> [String: Int] {
        reports.filter { $0.status == .open }
            .reduce(into: [:]) { counts, report in
                if let id = report.groupId { counts[id, default: 0] += 1 }
            }
    }
}

/// One group's admin page: reloads after each action so it always shows the saved state.
@Observable @MainActor
final class AdminGroupDetailViewModel {
    private let store: DataStore
    private(set) var group: AdminGroup
    /// nil after the group was deleted.
    private(set) var isDeleted = false

    init(store: DataStore, group: AdminGroup) {
        self.store = store
        self.group = group
    }

    func reload() async {
        let id = group.id
        switch group.module {
        case .jamiya:
            if let j = try? await store.get(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(id)") {
                group = AdminGroup(source: .jamiya(j))
            } else { isDeleted = true }
        case .lammah:
            if let l = try? await store.get(Lammah.self, at: "\(FirestorePath.lammahs)/\(id)") {
                group = AdminGroup(source: .lammah(l))
            } else { isDeleted = true }
        case .qattah:
            if let q = try? await store.get(Qattah.self, at: "\(FirestorePath.qattahs)/\(id)") {
                group = AdminGroup(source: .qattah(q))
            } else { isDeleted = true }
        }
    }

    /// The small line under each member's name.
    nonisolated static func memberDetail(_ userId: String, in group: AdminGroup) -> String {
        let isHost = userId == group.hostId
        switch group.source {
        case .jamiya(let j):
            var parts: [String] = []
            if isHost { parts.append("Host") }
            if (j.invitedIds ?? []).contains(userId) { parts.append("Invited") }
            if let turn = j.turns[userId] { parts.append("Round \(turn)") }
            if j.status == .active { parts.append(j.isReceiving(userId) ? "Receiving this round" : j.hasPaid(userId) ? "Paid this round" : "Unpaid this round") }
            return parts.isEmpty ? "Member" : parts.joined(separator: " · ")
        case .lammah(let l):
            if isHost { return "Host" }
            return l.invitedIds.contains(userId) ? "Invited" : "Going"
        case .qattah(let q):
            let paid = q.paid[userId] ?? .zero
            let share = q.shares[userId]
            let money = share.map { "\(paid.formatted()) of \($0.formatted()) paid" } ?? "\(paid.formatted()) paid"
            return isHost ? "Host · \(money)" : money
        }
    }
}
