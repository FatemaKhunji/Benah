// AdminAccountsViewModel.swift
// Task X3 (Sarah Aljannusani): the Accounts tab (find anyone, restrict / unrestrict) and
// one person's page (their groups and the reports about them).
//
// Only administrators can list every profile (users: allow list if isAdmin()).

import Foundation
import Observation

enum AccountFilter: String, CaseIterable, Identifiable, Sendable {
    case all, restricted, admins
    /// Admins the super admin deactivated: the filter button under Admins, shown only to
    /// the super admin and only while someone is deactivated.
    case deactivated
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "Users"
        case .restricted: "Restricted"
        case .admins: "Admins"
        case .deactivated: "Deactivated"
        }
    }

    /// The tabs at the top (Deactivated is a filter inside Admins, not a tab).
    static let tabs: [AccountFilter] = [.all, .restricted, .admins]
}

@Observable @MainActor
final class AdminAccountsViewModel {
    private let store: DataStore
    private(set) var users: [AppUser] = []
    private(set) var isLoading = true
    private(set) var error: String?
    /// Ids of deactivated admins (admins/{uid}.active == false). Only the super admin can
    /// read the admins collection, so it stays empty for everyone else.
    private(set) var deactivated: Set<String> = []

    init(store: DataStore) {
        self.store = store
    }

    func load(isSuperAdmin: Bool = false) async {
        do {
            users = try await store.list(AppUser.self, in: FirestorePath.users)
            error = nil
        } catch {
            self.error = "Couldn't load accounts. Pull down to try again."
        }
        if isSuperAdmin, let staff = try? await store.list(StaffRecord.self, in: FirestorePath.admins) {
            deactivated = Set(staff.filter { !$0.isActive }.compactMap(\.id))
        }
        isLoading = false
    }

    /// After a restrict / unrestrict, show the saved copy straight away.
    func replace(_ user: AppUser) {
        if let index = users.firstIndex(where: { $0.id == user.id }) { users[index] = user }
    }

    func count(_ filter: AccountFilter) -> Int {
        Self.filtered(users, filter: filter, search: "", deactivated: deactivated).count
    }

    func shown(_ filter: AccountFilter, search: String) -> [AppUser] {
        Self.filtered(users, filter: filter, search: search, deactivated: deactivated)
    }

    // MARK: Pure helpers (unit tested)

    /// Matches the name, the number (with or without spaces / +973) or the email.
    nonisolated static func filtered(_ users: [AppUser], filter: AccountFilter, search: String,
                                     now: Date = .now, deactivated: Set<String> = []) -> [AppUser] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        var digits = query.filter(\.isNumber)
        // "+973 3455…" → "3455…" (Bahrain numbers never start with 973 themselves).
        if digits.hasPrefix("973") { digits.removeFirst(3) }
        return users
            .filter { user in
                switch filter {
                // "Users" are members only: admins are in their own tab (29 Dec, Sarah).
                case .all: user.role != .admin
                case .restricted: user.isLimited(at: now)
                case .admins: user.role == .admin
                case .deactivated: user.role == .admin && deactivated.contains(user.id)
                }
            }
            .filter { user in
                guard !query.isEmpty else { return true }
                return user.fullName.lowercased().contains(query)
                    || (!digits.isEmpty && user.phone.contains(digits))
                    || (user.email?.lowercased().contains(query) ?? false)
            }
            .sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
    }

    /// The deleted accounts that weren't made again since: someone who deleted their account
    /// and signed up again shows only as their new, active account (31 Dec).
    /// Only the name and date of a deleted account are kept, and signing up again gives a new
    /// id, so it's matched by the full name on an account made after the deletion.
    nonisolated static func stillDeleted(_ deleted: [DeletedAccount], users: [AppUser]) -> [DeletedAccount] {
        func key(_ name: String) -> String {
            name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let newest = Dictionary(users.map { (key($0.fullName), $0.createdAt) }, uniquingKeysWith: max)
        let ids = Set(users.map(\.id))
        return deleted.filter { gone in
            if ids.contains(gone.id) { return false }
            guard let joined = newest[key(gone.name)] else { return true }
            return joined <= gone.deletedAt
        }
    }

    /// "Admin", "Restricted", "Active": the badge on each row.
    nonisolated static func statusText(for user: AppUser, now: Date = .now) -> String {
        if user.role == .admin { return "Admin" }
        return user.isLimited(at: now) ? "Restricted" : "Active"
    }

    /// "Restricted until Wed 23 Dec" / "Restricted until an admin lifts it".
    nonisolated static func restrictionText(for user: AppUser, now: Date = .now) -> String? {
        guard user.isLimited(at: now) else { return nil }
        guard let until = user.restrictedUntil else { return "Restricted until an admin lifts it" }
        return "Restricted until \(until.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
    }
}

/// One person's page: what they're in and what was reported about them.
@Observable @MainActor
final class AdminPersonViewModel {
    private let store: DataStore
    let userId: String
    private(set) var groups: [AdminGroup] = []
    private(set) var reportsAbout: [Report] = []
    private(set) var reportsBy: [Report] = []
    private(set) var isLoading = true

    init(store: DataStore, userId: String) {
        self.store = store
        self.userId = userId
    }

    var hostingCount: Int { groups.filter { $0.hostId == userId }.count }

    func load() async {
        async let jamiyas = (try? await store.list(Jamiya.self, in: FirestorePath.jamiyas,
                                             whereArray: "memberIds", contains: userId)) ?? []
        async let lammahs = (try? await store.list(Lammah.self, in: FirestorePath.lammahs,
                                             whereArray: "participantIds", contains: userId)) ?? []
        async let qattahs = (try? await store.list(Qattah.self, in: FirestorePath.qattahs,
                                             whereArray: "participantIds", contains: userId)) ?? []
        async let about = (try? await store.list(Report.self, in: FirestorePath.reports,
                                           whereField: "aboutUserId", equals: userId)) ?? []
        async let by = (try? await store.list(Report.self, in: FirestorePath.reports,
                                        whereField: "reporterId", equals: userId)) ?? []
        let all = await jamiyas.map { AdminGroup(source: .jamiya($0)) }
            + lammahs.map { AdminGroup(source: .lammah($0)) }
            + qattahs.map { AdminGroup(source: .qattah($0)) }
        groups = all.sorted { $0.createdAt > $1.createdAt }
        reportsAbout = await about.sorted { $0.createdAt > $1.createdAt }
        reportsBy = await by.sorted { $0.createdAt > $1.createdAt }
        isLoading = false
    }
}
