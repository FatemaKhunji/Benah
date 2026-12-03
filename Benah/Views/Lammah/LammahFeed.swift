// LammahFeed.swift
// Live list of the signed-in user's Lammahs, plus the names of everyone in them.
//
// 📘 Learning note
// The Lammah home screen creates ONE feed and listens to Firestore (or the sample
// data). Every Lammah screen reads from the same feed, so when someone votes on
// another phone, all open screens update by themselves.
// Screens change a Lammah by editing a copy and calling `feed.save(copy)`.

import Foundation
import Observation

@Observable
@MainActor
final class LammahFeed {
    private(set) var lammahs: [Lammah] = []
    private(set) var isLoaded = false
    /// userId → profile, loaded on demand so we can show names.
    private(set) var users: [String: AppUser] = [:]
    /// The signed-in user's "Your people" and saved groups (for inviting).
    private(set) var people: [Person] = []
    private(set) var savedGroups: [SavedGroup] = []

    @ObservationIgnored private weak var session: AppSession?

    var currentUserId: String? { session?.userId }

    func lammah(_ id: String) -> Lammah? { lammahs.first { $0.id == id } }

    // MARK: Listening

    func start(session: AppSession) async {
        self.session = session
        guard let uid = session.userId else { return }
        if let me = session.currentUser { users[me.id] = me }
        await loadPeople(uid: uid, store: session.store)
        do {
            for try await items in session.store.listen(Lammah.self, in: FirestorePath.lammahs,
                                                        whereArray: "participantIds", contains: uid) {
                lammahs = items.sorted { $0.createdAt > $1.createdAt }
                isLoaded = true
                await loadNames(for: items.flatMap(\.participantIds), store: session.store)
            }
        } catch {
            session.lastError = error.localizedDescription
            isLoaded = true
        }
    }

    private func loadPeople(uid: String, store: DataStore) async {
        people = (try? await store.list(Person.self, in: FirestorePath.people(of: uid))) ?? []
        savedGroups = (try? await store.list(SavedGroup.self, in: FirestorePath.savedGroups(of: uid))) ?? []
    }

    private func loadNames(for ids: [String], store: DataStore) async {
        for id in Set(ids) where users[id] == nil {
            if let user = try? await store.get(AppUser.self, at: FirestorePath.user(id)) {
                users[id] = user
            }
        }
    }

    // MARK: Names

    /// "Maryam Ali", or "Fatima Ahmed (You)" for the signed-in user.
    func name(_ userId: String, markYou: Bool = true) -> String {
        let base = users[userId]?.fullName
            ?? people.first { $0.userId == userId || $0.id == userId }?.name
            ?? "Member"
        return markYou && userId == currentUserId ? "\(base) (You)" : base
    }

    func firstName(_ userId: String) -> String {
        users[userId]?.firstName ?? name(userId, markYou: false).split(separator: " ").first.map(String.init) ?? "Member"
    }

    func initials(_ userId: String) -> String { name(userId, markYou: false).initials }

    /// "Ali and Noor", "Huda, Sara and Ali"
    func firstNames(_ ids: [String]) -> String {
        let names = ids.map { firstName($0) }
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
    }

    // MARK: Saving

    func save(_ lammah: Lammah) async {
        guard let session else { return }
        var copy = lammah
        if let index = lammahs.firstIndex(where: { $0.id == copy.id }) {
            lammahs[index] = copy // show the change straight away
        } else {
            copy.createdAt = .now
            lammahs.insert(copy, at: 0)
        }
        do {
            try await session.store.set(copy, at: "\(FirestorePath.lammahs)/\(copy.id)")
        } catch {
            session.lastError = error.localizedDescription
        }
    }

    func newId() -> String { session?.store.newId() ?? UUID().uuidString }

    /// Finds a Lammah by its join code ("LMH-5T2C"), whether or not you are in it yet.
    func find(code: String) async -> Lammah? {
        guard let session else { return nil }
        let wanted = code.uppercased().trimmingCharacters(in: .whitespaces)
        let all = (try? await session.store.list(Lammah.self, in: FirestorePath.lammahs)) ?? []
        return all.first { $0.joinCode.uppercased() == wanted }
    }

    /// Creates the Qattah that collects a Lammah's costs (shares per household).
    func createLinkedQattah(for lammah: Lammah, breakdown: CostBreakdown) async -> String? {
        guard let session else { return nil }
        let id = session.store.newId()
        var shares: [String: Money] = [:]
        for row in breakdown.rows { shares[row.userId] = row.amount }
        let qattah = Qattah(id: id, title: lammah.title, kind: .custom, hostId: lammah.hostId,
                            participantIds: breakdown.rows.map(\.userId), total: breakdown.costs.total,
                            shares: shares, linkedLammahId: lammah.id)
        do {
            try await session.store.set(qattah, at: "\(FirestorePath.qattahs)/\(id)")
            return id
        } catch {
            session.lastError = error.localizedDescription
            return nil
        }
    }
}
