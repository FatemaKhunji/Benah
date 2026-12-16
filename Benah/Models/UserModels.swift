// UserModels.swift
// Data about people: the signed-in user, "Your people", and saved groups.
//
// 📘 Learning note
// These are plain Swift structs. `Codable` lets them be turned into a dictionary
// for Firestore and back again automatically. They don't import Firebase at all.
//
// Firestore paths (see docs/ARCHITECTURE.md):
//   users/{userId}                       → AppUser
//   users/{userId}/people/{personId}     → Person        ("Your people")
//   users/{userId}/savedGroups/{groupId} → SavedGroup

import Foundation

struct AppUser: Codable, Identifiable, Hashable, Sendable {
    enum Role: String, Codable, Sendable { case member, admin }
    /// "limited" = restricted by an administrator (the restricted-account flow in Figma).
    enum AccountStatus: String, Codable, Sendable { case active, limited }
    enum Language: String, Codable, Sendable { case english = "en", arabic = "ar" }

    var id: String
    var firstName: String
    var surname: String
    /// Local Bahrain number without +973, e.g. "3XXXXXXX".
    var phone: String
    var email: String?
    var isEmailVerified: Bool = false
    var language: Language = .english
    var notificationsEnabled: Bool = true
    /// Notification topics this person turned OFF in Preferences (raw values of `NotificationTopic`).
    /// Optional so profiles saved before this field still load.
    var disabledNotificationTopics: [String]?
    /// Groups this person muted from the group menu : no phone alerts from them.
    /// Optional so profiles saved before this field still load.
    var mutedGroupIds: [String]?
    var role: Role = .member
    var status: AccountStatus = .active
    var createdAt: Date = .now
    /// When this person agreed to the Jam'iya terms. Asked once per account, the first
    /// time they create OR join (not again for the other role, not again on a new phone).
    var termsAcceptedAt: Date?

    var fullName: String { "\(firstName) \(surname)" }

    func wantsNotifications(about topic: NotificationTopic) -> Bool {
        notificationsEnabled && !(disabledNotificationTopics ?? []).contains(topic.rawValue)
    }
    var initials: String { fullName.initials }
    var isLimited: Bool { status == .limited }
    /// True when this person muted the group with this id.
    func hasMuted(_ groupId: String) -> Bool {
        (mutedGroupIds ?? []).contains(groupId)
    }
}

/// The notification switches on Profile → Preferences (Figma: LanguageNotifications).
enum NotificationTopic: String, CaseIterable, Identifiable, Sendable {
    case paymentReminders, invitations, lammahUpdates, swapRequests, collectionUpdates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paymentReminders: "Payment reminders"
        case .invitations: "Invitations & join requests"
        case .lammahUpdates: "Lammah updates"
        case .swapRequests: "Turn swap requests"
        case .collectionUpdates: "Collection updates"
        }
    }

    var subtitle: String {
        switch self {
        case .paymentReminders: "Due dates and unpaid amounts"
        case .invitations: "When someone invites you or asks to join"
        case .lammahUpdates: "Votes, plan changes and reminders"
        case .swapRequests: "Requests to swap your Jam’iya turn"
        case .collectionUpdates: "New contributions to collections you host"
        }
    }
}

/// Someone in "Your people". `userId` is set when that person has a Benah account.
struct Person: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var phone: String?
    var userId: String?
    /// Extra line under the name, e.g. "Cousin" or "Office".
    var detail: String?

    var initials: String { name.initials }
}

/// A named collection of people, e.g. "Family (6 people)".
struct SavedGroup: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var personIds: [String]
    var createdAt: Date = .now
}
