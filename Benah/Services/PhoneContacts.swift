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
}

enum PhoneContacts {
    enum Access { case notAsked, allowed, denied }

    static var access: Access {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        default: .allowed // authorized, or limited to the contacts the person picked
        }
    }

    /// Shows the iOS permission pop-up (only the first time). Returns true if allowed.
    static func requestAccess() async -> Bool {
        (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    /// Every contact with a phone number, one row per number, sorted by name.
    static func load() async -> [PhoneContact] {
        await Task.detached(priority: .userInitiated) { () -> [PhoneContact] in
            let keys: [CNKeyDescriptor] = [CNContactGivenNameKey as CNKeyDescriptor,
                                           CNContactFamilyNameKey as CNKeyDescriptor,
                                           CNContactPhoneNumbersKey as CNKeyDescriptor]
            var result: [PhoneContact] = []
            var seen: Set<String> = []
            try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                for number in contact.phoneNumbers {
                    let phone = normalise(number.value.stringValue)
                    guard phone.count == 8, !seen.contains(phone) else { continue }
                    seen.insert(phone)
                    result.append(PhoneContact(id: "\(contact.identifier)-\(phone)",
                                               name: name.isEmpty ? phone : name, phone: phone))
                }
            }
            return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }.value
    }

    /// Digits only, last 8 (Bahrain mobile numbers).
    static func normalise(_ raw: String) -> String {
        String(raw.filter(\.isNumber).suffix(8))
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
