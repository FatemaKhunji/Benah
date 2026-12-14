// YourGroupsViewModel.swift
// Task H5 · Your groups (Sarah Aljannusani).
// Saved groups are people you invite together again and again, e.g. "Family" or
// "Uni friends". Pick the group once, and every member is ticked when you start a
// Jam'iya instead of choosing them one by one.
//
//   users/{myId}/savedGroups/{groupId} → SavedGroup (name + the members' Benah user ids)
//
// Only you can read or change your groups (firestore.rules). Members are Benah users,
// picked from the phone's contacts with the shared PeoplePicker.
//
// 📘 Learning note: one view model, three screens
// The list (Profile → Your groups), the group's own screen and Home's "Your Groups"
// all show the same Firestore collection. `listen` keeps `groups` up to date, so a
// group saved on one screen appears on the others straight away.

import Foundation
import Observation

@Observable
@MainActor
final class YourGroupsViewModel {
    private(set) var groups: [SavedGroup] = []
    private(set) var isLoading = true
    private(set) var errorMessage: String?

    /// A group name can't be longer than this (it has to fit under a circle on Home).
    nonisolated static let maxNameLength = 30
    /// The most people in one group (a Jam'iya has at most 20 members, so this is plenty).
    nonisolated static let maxMembers = 30
    /// The most lists one person can have (WhatsApp allows 20 too), so Home stays tidy.
    nonisolated static let maxLists = 20

    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    private var myId: String? { session.userId }

    func group(_ id: String) -> SavedGroup? { groups.first { $0.id == id } }

    /// Keeps `groups` up to date. Call it from `.task { }`: it stops when the screen closes.
    func start() async {
        guard let uid = myId else { return }
        do {
            for try await items in session.store.listen(SavedGroup.self, in: FirestorePath.savedGroups(of: uid)) {
                groups = items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                isLoading = false
                errorMessage = nil
                // Load the members' names once, for the rows and the faces.
                await MemberNames.shared.load(Array(Set(items.flatMap(\.personIds))), from: session.store)
            }
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    // MARK: - Checking a group before it's saved

    nonisolated static func cleanName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// nil when the name is fine, otherwise the message to show under the field.
    func nameError(_ name: String, editing id: String? = nil) -> String? {
        Self.nameError(name, existing: groups, editing: id)
    }

    /// The same check without Firestore, so the unit tests can call it (BenahTests/YourGroupsTests).
    nonisolated static func nameError(_ name: String, existing: [SavedGroup], editing id: String? = nil) -> String? {
        let clean = cleanName(name)
        if clean.isEmpty { return "Give the list a name." }
        if clean.count > maxNameLength { return "Keep it under \(maxNameLength) characters." }
        // A name has to read like a name: "@@@4389…" or "12345" isn't one.
        // Any language counts (English or Arabic letters); numbers and emoji are fine beside them.
        if !clean.contains(where: \.isLetter) { return "Use at least one letter in the name." }
        let taken = existing.contains {
            $0.id != id && $0.name.compare(clean, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        return taken ? "You already have a list called \(clean)." : nil
    }

    /// nil when the people are fine. Two lists with exactly the same people would be the
    /// same list twice, so that's refused; lists that only share some people are fine
    /// (your sister can be on Family and on Shopping).
    func membersError(_ ids: Set<String>, editing id: String? = nil) -> String? {
        Self.membersError(ids, existing: groups, editing: id, myId: myId)
    }

    nonisolated static func membersError(_ ids: Set<String>, existing: [SavedGroup],
                                         editing id: String? = nil, myId: String? = nil) -> String? {
        let people = ids.subtracting([myId].compactMap { $0 })
        guard !people.isEmpty else { return nil }
        guard let twin = existing.first(where: { $0.id != id && Set($0.personIds) == people }) else { return nil }
        return "Your list \(twin.name) already has exactly these people."
    }

    /// True when a new list can't be made because there are already `maxLists`.
    var isFull: Bool { groups.count >= Self.maxLists }

    // MARK: - Saving

    /// Creates a new group and returns its id.
    @discardableResult
    func create(name: String, memberIds: Set<String>) async throws -> String {
        guard let uid = myId else { throw GroupError.signedOut }
        let id = session.store.newId()
        let group = SavedGroup(id: id, name: Self.cleanName(name),
                               personIds: memberIds.filter { $0 != uid }.sorted())
        try await session.store.create(group, at: "\(FirestorePath.savedGroups(of: uid))/\(id)")
        return id
    }

    /// Saves a new name and/or new members for an existing group.
    func save(_ id: String, name: String, memberIds: Set<String>) async throws {
        guard let uid = myId else { throw GroupError.signedOut }
        let clean = Self.cleanName(name)
        let members = memberIds.filter { $0 != uid }.sorted()
        _ = try await session.store.update(SavedGroup.self, at: "\(FirestorePath.savedGroups(of: uid))/\(id)") { group in
            group.name = clean
            group.personIds = members
        }
    }

    /// Takes one person out of a group.
    func remove(_ memberId: String, from id: String) async throws {
        guard let group = group(id) else { return }
        try await save(id, name: group.name, memberIds: Set(group.personIds).subtracting([memberId]))
    }

    func delete(_ id: String) async throws {
        guard let uid = myId else { throw GroupError.signedOut }
        try await session.store.delete(at: "\(FirestorePath.savedGroups(of: uid))/\(id)")
    }

    enum GroupError: LocalizedError {
        case signedOut
        var errorDescription: String? { "Please log in again." }
    }
}

// MARK: - Text for the rows

extension SavedGroup {
    /// "You + 2": you are always in what you start, so the count shows you
    /// next to the people saved on the list. (Invite chips still say "Uni · 2",
    /// because there the number is the people you are inviting.)
    var countText: String { personIds.isEmpty ? "Just you" : "You + \(personIds.count)" }

    /// What VoiceOver reads: "you and 2 others".
    var countSpoken: String {
        switch personIds.count {
        case 0: return "just you"
        case 1: return "you and 1 other"
        default: return "you and \(personIds.count) others"
        }
    }

    /// "Ali, Huda and 3 more" (first names, so it fits on one line).
    @MainActor
    var membersText: String {
        let names = personIds.map { MemberNames.shared.firstName($0) }
        switch names.count {
        case 0: return "No one yet"
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        case 3: return "\(names[0]), \(names[1]) and \(names[2])"
        default: return "\(names[0]), \(names[1]) and \(names.count - 2) more"
        }
    }
}
