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
    /// The most this person wants to spend in a month (Profile → Payment history → Monthly limit).
    /// nil = no limit. Optional so profiles saved before this field still load.
    var monthlyLimit: Money?
    var appLockEnabled: Bool?
    /// Shown once per account: the Monthly limit offer in Payment history, and the tip after the first payment.
    /// Optional so profiles saved before these fields still load.
    var seenLimitPrompt: Bool?
    var seenPaymentTip: Bool?
    var role: Role = .member
    var status: AccountStatus = .active
    var createdAt: Date = .now
    /// When this person agreed to the Jam'iya terms. Asked once per account, the first
    /// time they create OR join (not again for the other role, not again on a new phone).
    var termsAcceptedAt: Date?
    /// The same for the Lammah and the Qattah rules.
    /// Optional so profiles saved before these fields still load.
    var lammahTermsAcceptedAt: Date?
    var qattahTermsAcceptedAt: Date?
    /// Set by an administrator with "Restrict account" (task X3): when the restriction ends by
    /// itself. nil while `status` is "limited" means "until an admin lifts it".
    var restrictedUntil: Date?
    /// Old place of the restriction reason. No longer written: the reason is private now and
    /// lives in restrictions/{userId} (see AccountRestriction). Kept so old profiles still load,
    /// and set to nil on every restrict / lift so any old copy is removed from the profile.
    var restrictionNote: String?

    var fullName: String { "\(firstName) \(surname)" }

    func hasAcceptedTerms(for module: Module) -> Bool {
        switch module {
        case .jamiya: termsAcceptedAt != nil
        case .lammah: lammahTermsAcceptedAt != nil
        case .qattah: qattahTermsAcceptedAt != nil
        }
    }

    mutating func acceptTerms(for module: Module, at date: Date = .now) {
        switch module {
        case .jamiya: termsAcceptedAt = date
        case .lammah: lammahTermsAcceptedAt = date
        case .qattah: qattahTermsAcceptedAt = date
        }
    }

    func wantsNotifications(about topic: NotificationTopic) -> Bool {
        notificationsEnabled && !(disabledNotificationTopics ?? []).contains(topic.rawValue)
    }

    /// The topics switched off. An older account that turned "All notifications" off counts as
    /// having every topic off, so one topic can be switched on by itself.
    var offTopics: Set<String> {
        notificationsEnabled ? Set(disabledNotificationTopics ?? []) : Set(NotificationTopic.allCases.map(\.rawValue))
    }

    /// "All notifications" shows as on only when every topic is on.
    var allNotificationsOn: Bool {
        notificationsEnabled && Set(disabledNotificationTopics ?? []).isDisjoint(with: NotificationTopic.allCases.map(\.rawValue))
    }

    /// Saves which topics are off. `notificationsEnabled` stays false only when all of them are.
    mutating func setOffTopics(_ off: Set<String>) {
        let known = Set(NotificationTopic.allCases.map(\.rawValue))
        let offKnown = off.intersection(known)
        disabledNotificationTopics = offKnown.sorted()
        notificationsEnabled = offKnown.count < known.count
    }
    var initials: String { fullName.initials }
    /// Restricted right now: "limited", and a timed restriction hasn't ended yet.
    var isLimited: Bool { isLimited(at: .now) }
    func isLimited(at date: Date) -> Bool {
        guard status == .limited else { return false }
        guard let restrictedUntil else { return true }
        return date < restrictedUntil
    }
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

/// A restricted account (task X3) can't join new groups, also by accepting an invitation.
/// Declining and leaving still work.
enum AccountLimitError: LocalizedError, Equatable {
    case restricted
    var errorDescription: String? {
        "Your account is restricted, so you can't join new groups right now. You can still decline the invitation."
    }
}
