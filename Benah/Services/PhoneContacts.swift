// PhoneContacts.swift
// Reads the phone's contacts so people can be invited straight from them
// (no separate friends list inside Benah).
//
// 📘 Learning note
// iOS asks the person once ("Allow Benah to access your contacts?"). The text in that
// pop-up comes from NSContactsUsageDescription in Info.plist. If they say no, the app
// can only ask them to change it in Settings.
// Phone numbers are compared by their last 8 digits, so "+973 3912 3456",
// "0097339123456" and "39123456" all match the same Benah account.

import Foundation
import Contacts

struct PhoneContact: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// Last 8 digits, e.g. "39123456".
    let phone: String
    /// The phone's contact card this number belongs to (one card can have several numbers).
    var contactId: String = ""
}

enum PhoneContacts {
    /// notAsked: never answered · limited: only the contacts the person picked ·
    /// allowed: all contacts · denied: off (or restricted by Screen Time).
    enum Access: Equatable, Sendable { case notAsked, limited, allowed, denied }

    static var access: Access { access(for: CNContactStore.authorizationStatus(for: .contacts)) }

    static func access(for status: CNAuthorizationStatus) -> Access {
        switch status {
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        case .limited: .limited
        default: .allowed
        }
    }

    /// Shows the iOS permission pop-up (only the first time). Returns true if allowed.
    static func requestAccess() async -> Bool {
        (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    /// Asks only if the person has never answered; otherwise does nothing (no repeat prompts).
    @discardableResult
    static func requestAccessIfNeeded() async -> Access {
        if access == .notAsked { _ = await requestAccess() }
        return access
    }

    /// Every contact with a phone number, one row per number, sorted by name.
    /// With limited access this is only the contacts the person shared.
    static func load() async -> [PhoneContact] {
        await Task.detached(priority: .userInitiated) { () -> [PhoneContact] in
            let keys: [CNKeyDescriptor] = [CNContactGivenNameKey as CNKeyDescriptor,
                                           CNContactFamilyNameKey as CNKeyDescriptor,
                                           CNContactPhoneNumbersKey as CNKeyDescriptor]
            var entries: [(id: String, name: String, numbers: [String])] = []
            try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                entries.append((contact.identifier, name, contact.phoneNumbers.map(\.value.stringValue)))
            }
            return rows(from: entries)
        }.value
    }

    /// One row per Bahrain number (8 digits), sorted by name. The same number saved twice
    /// (two cards, or "+973…" and "3…") appears once, so nobody is listed or invited twice.
    static func rows(from entries: [(id: String, name: String, numbers: [String])]) -> [PhoneContact] {
        var result: [PhoneContact] = []
        var seen: Set<String> = []
        for entry in entries {
            for number in entry.numbers {
                let phone = normalise(number)
                guard phone.count == 8, seen.insert(phone).inserted else { continue }
                result.append(PhoneContact(id: "\(entry.id)-\(phone)",
                                           name: entry.name.isEmpty ? phone : entry.name, phone: phone,
                                           contactId: entry.id))
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// What the invite list shows: each person once. A card's numbers that are on Benah show
    /// as one row per Benah account (never the same account twice, even from two cards); a card
    /// with no number on Benah shows once, whatever how many numbers it has.
    static func displayRows(_ rows: [PhoneContact], benahUserId: (String) -> String?) -> [PhoneContact] {
        var shownUsers: Set<String> = []
        var shownCards: Set<String> = []
        var result: [PhoneContact] = []
        let cardsOnBenah = Set(rows.filter { benahUserId($0.phone) != nil }.map(\.contactId))
        for row in rows {
            if let uid = benahUserId(row.phone) {
                if shownUsers.insert(uid).inserted { result.append(row) }
            } else if !cardsOnBenah.contains(row.contactId), shownCards.insert(row.contactId).inserted {
                result.append(row)
            }
        }
        return result
    }

    /// Digits only, last 8 (Bahrain mobile numbers).
    static func normalise(_ raw: String) -> String {
        String(raw.filter(\.isNumber).suffix(8))
    }

    /// One typed number: whose it is, nobody's, or the search didn't work (no connection).
    enum Lookup: Equatable, Sendable { case found(AppUser), notOnBenah, failed }

    static func lookUp(_ digits: String, in store: DataStore) async -> Lookup {
        await lookUp(owner: { try await store.get(PhoneIndexEntry.self, at: FirestorePath.phoneIndex(digits))?.userId },
                     profile: { try await store.get(AppUser.self, at: FirestorePath.user($0)) })
    }

    static func lookUp(owner: () async throws -> String?, profile: (String) async throws -> AppUser?) async -> Lookup {
        do {
            guard let id = try await owner(), let user = try await profile(id) else { return .notOnBenah }
            return .found(user)
        } catch let error as NSError where error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
            return .notOnBenah // an account I may not see: as if it weren't there
        } catch {
            return .failed
        }
    }

    /// Which of these numbers belong to Benah users, keyed by 8-digit number.
    /// Reads phoneIndex/{number} for each, then that user's profile.
    static func benahUsers(withNumbers numbers: [String], in store: DataStore) async -> [String: AppUser] {
        let unique = Set(numbers.map(normalise).filter { $0.count == 8 })
        return await withTaskGroup(of: (String, AppUser?).self) { group in
            for digits in unique {
                group.addTask {
                    guard let entry = try? await store.get(PhoneIndexEntry.self, at: FirestorePath.phoneIndex(digits)),
                          let user = try? await store.get(AppUser.self, at: FirestorePath.user(entry.userId))
                    else { return (digits, nil) }
                    return (digits, user)
                }
            }
            var found: [String: AppUser] = [:]
            for await (digits, user) in group {
                if let user { found[digits] = user }
            }
            return found
        }
    }
}
