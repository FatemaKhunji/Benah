// AdminAccountsViewModel.swift
// Task X3 (Sarah Aljannusani): the Accounts tab (find anyone, restrict / unrestrict) and
// one person's page (their groups and the reports about them).
//
// Only administrators can list every profile (users: allow list if isAdmin()).

import Foundation
import Observation

enum AccountFilter: String, CaseIterable, Identifiable, Sendable {
    case all, restricted, admins
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .restricted: "Restricted"
        case .admins: "Admins"
        }
    }
}

@Observable @MainActor
final class AdminAccountsViewModel {
    private let store: DataStore
    private(set) var users: [AppUser] = []
    private(set) var isLoading = true
    private(set) var error: String?

    init(store: DataStore) {
        self.store = store
    }

    func load() async {
        do {
            users = try await store.list(AppUser.self, in: FirestorePath.users)
            error = nil
        } catch {
            self.error = "Couldn't load accounts. Pull down to try again."
        }
        isLoading = false
    }

    /// After a restrict / unrestrict, show the saved copy straight away.
    func replace(_ user: AppUser) {
        if let index = users.firstIndex(where: { $0.id == user.id }) { users[index] = user }
    }

    func count(_ filter: AccountFilter) -> Int { Self.filtered(users, filter: filter, search: "").count }

    func shown(_ filter: AccountFilter, search: String) -> [AppUser] {
        Self.filtered(users, filter: filter, search: search)
    }

    // MARK: Pure helpers (unit tested)

    /// Matches the name, the number (with or without spaces / +973) or the email.
    nonisolated static func filtered(_ users: [AppUser], filter: AccountFilter, search: String,
                                     now: Date = .now) -> [AppUser] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        var digits = query.filter(\.isNumber)
        // "+973 3455…" → "3455…" (Bahrain numbers never start with 973 themselves).
        if digits.hasPrefix("973") { digits.removeFirst(3) }
        return users
            .filter { user in
                switch filter {
                case .all: true
                case .restricted: user.isLimited(at: now)
                case .admins: user.role == .admin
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

    /// "Admin", "Deactivated", "Restricted", "Active": the badge on each row.
    nonisolated static func statusText(for user: AppUser, now: Date = .now) -> String {
        if user.role == .admin { return "Admin" }
        if user.isDeactivated { return "Deactivated" }
        return user.isLimited(at: now) ? "Restricted" : "Active"
    }

    /// The badge colour for `statusText`: deactivated is grey (switched off).
    nonisolated static func statusTone(for user: AppUser, now: Date = .now) -> BadgeTone {
        switch statusText(for: user, now: now) {
        case "Admin": .brand
        case "Deactivated": .neutral
        case "Restricted": .danger
        default: .success
        }
    }

    /// "Deactivated on Fri 25 Dec", or nil when the account isn't deactivated.
    nonisolated static func deactivationText(for user: AppUser) -> String? {
        guard let date = user.deactivatedAt else { return nil }
        return "Deactivated on \(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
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
