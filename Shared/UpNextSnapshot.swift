// UpNextSnapshot.swift
// The small summary the app saves for the "Up next" widget: the next step in each
// module (Jam'iya, Lammah, Qattah). This file is in BOTH targets (the app writes it,
// the widget reads it), so it must not use anything else from the app.
//
// 📘 Learning note: why the Keychain and not an App Group?
// A widget runs as a separate program, so it can't see the app's memory or files.
// The usual way to share data is an App Group, but free (personal) Apple developer
// teams can't use App Groups. Keychain Sharing works on free teams, and the summary
// is tiny, so the app saves it as one Keychain item that both targets can read.
// It is readable after the phone's first unlock (widgets refresh while it's locked).

import Foundation
import Security

/// Which module an Up next line belongs to. (The app's own `Module` isn't shared with the widget.)
enum UpNextModule: String, Codable, Sendable, CaseIterable {
    case jamiya, lammah, qattah
}

/// One line on the widget: the next step in one module.
struct UpNextItem: Codable, Equatable, Identifiable, Sendable {
    enum Step: String, Codable, Sendable {
        /// Jam'iya: this round's payment isn't made yet. `date` = the due day (00:00 Bahrain).
        case payJamiya
        /// Jam'iya: paid this round. `date` = the next round's payment day.
        case jamiyaNextPayment
        /// Jam'iya: not started yet. `date` = the start day, if one is set.
        case jamiyaStarts
        /// Jam'iya: an invitation I haven't answered.
        case jamiyaInvitation
        /// Lammah: mark which days I'm free.
        case lammahAvailability
        /// Lammah: vote on a date / a place.
        case lammahDateVote
        case lammahVenueVote
        /// Lammah: date and place fixed. `date` = the outing.
        case lammahOuting
        /// Qattah: my share still to pay. `amountFils` = what's left.
        case qattahShare
        /// Qattah: vote on what to do with the money.
        case qattahVote

        /// Something the user has to do (comes before things that are just coming up).
        var needsAction: Bool {
            switch self {
            case .payJamiya, .jamiyaInvitation, .lammahAvailability, .lammahDateVote,
                 .lammahVenueVote, .qattahShare, .qattahVote: true
            case .jamiyaNextPayment, .jamiyaStarts, .lammahOuting: false
            }
        }
    }

    var id: String
    var module: UpNextModule
    var step: Step
    /// The group's name, e.g. "Office circle".
    var title: String
    /// A short line under it, e.g. "round 3 of 5". Never an amount (it shows on the Lock Screen).
    var detail: String
    var date: Date? = nil
    var amountFils: Int? = nil
    /// How far the group is, e.g. 2 of 8 joined (the round Lock Screen widget's ring).
    /// Optional, so a summary saved by an older version of the app still loads.
    var progress: Progress? = nil

    struct Progress: Codable, Equatable, Sendable {
        var done: Int
        var total: Int
    }

    /// By date, with no date last. The id keeps ties in the same order every time.
    static func sooner(_ a: UpNextItem, _ b: UpNextItem) -> Bool {
        (a.date ?? .distantFuture, a.id) < (b.date ?? .distantFuture, b.id)
    }

    /// Most urgent first: things to do before things coming up, then by date (no date last).
    static func moreUrgent(_ a: UpNextItem, _ b: UpNextItem) -> Bool {
        if a.step.needsAction != b.step.needsAction { return a.step.needsAction }
        return (a.date ?? .distantFuture) < (b.date ?? .distantFuture)
    }
}

/// Everything the widget shows. `items`: at most one per module, most urgent first.
struct UpNextSnapshot: Codable, Equatable, Sendable {
    var items: [UpNextItem]
    /// The large "This week" widget: everything coming up, not just one per module.
    /// Holds a few days more than a week, so the list stays right if the app isn't opened.
    /// Optional, so a summary saved by an older version of the app still loads.
    var week: [UpNextItem]? = nil
}

/// Saves and loads the snapshot in the shared Keychain item.
enum UpNextStore {
    /// The widget's kind, used by the app to ask WidgetKit for a refresh.
    static let widgetKind = "UpNextWidget"

    private static let service = "com.benah.upnext"
    private static let account = "snapshot"
    /// Must match `keychain-access-groups` in both targets' .entitlements files.
    private static let groupSuffix = "com.benah.shared"

    static func load() -> UpNextSnapshot? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(UpNextSnapshot.self, from: data)
    }

    static func save(_ snapshot: UpNextSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(baseQuery() as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery()
            add.merge(attributes) { $1 }
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    /// Signed out: nothing about this account stays on the widget.
    static func clear() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private static func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group = accessGroup { query[kSecAttrAccessGroup as String] = group }
        return query
    }

    /// "<TEAM ID>.com.benah.shared". The team ID part isn't known until the app is signed,
    /// so it's read from a Keychain item this target owns (its default access group
    /// starts with the same team ID).
    private static let accessGroup: String? = {
        let probe: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.benah.teamprobe",
            kSecAttrAccount as String: "probe",
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var query = probe
        query[kSecReturnAttributes as String] = true
        var result: AnyObject?
        var status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            status = SecItemAdd(query as CFDictionary, &result)
        }
        guard status == errSecSuccess,
              let attributes = result as? [String: Any],
              let group = attributes[kSecAttrAccessGroup as String] as? String,
              let teamID = group.split(separator: ".").first else { return nil }
        return "\(teamID).\(groupSuffix)"
    }()
}
