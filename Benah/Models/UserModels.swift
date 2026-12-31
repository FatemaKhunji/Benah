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
    /// Modules this person was already using before their agreement was saved (raw values of
    /// `Module`), so the rules aren't shown again. Kept apart from the dates above: nobody is
    /// recorded as agreeing on a day they didn't. See `ModuleUse`.
    /// Optional so profiles saved before this field still load.
    var usedModules: [String]?
    /// Set by an administrator with "Restrict account" (task X3): when the restriction ends by
    /// itself. nil while `status` is "limited" means "until an admin lifts it".
    var restrictedUntil: Date?
    /// Old place of the restriction reason. No longer written: the reason is private now and
    /// lives in restrictions/{userId} (see AccountRestriction). Kept so old profiles still load,
    /// and set to nil on every restrict / lift so any old copy is removed from the profile.
    var restrictionNote: String?

    var fullName: String { "\(firstName) \(surname)" }

    func hasAcceptedTerms(for module: Module) -> Bool {
        termsDate(for: module) != nil
    }

    func termsDate(for module: Module) -> Date? {
        switch module {
        case .jamiya: termsAcceptedAt
        case .lammah: lammahTermsAcceptedAt
        case .qattah: qattahTermsAcceptedAt
        }
    }

    /// The rules are only for someone new to the module: not agreed to yet, and never used it.
    func needsTerms(for module: Module) -> Bool {
        !hasAcceptedTerms(for: module) && !(usedModules ?? []).contains(module.rawValue)
    }

    mutating func markUsed(_ modules: Set<Module>) {
        usedModules = Set((usedModules ?? []) + modules.map(\.rawValue)).sorted()
    }

    /// This profile, with the agreements that only `other` has.
    func keepingAgreements(of other: AppUser) -> AppUser {
        var user = self
        for module in Module.allCases where !hasAcceptedTerms(for: module) {
            if let date = other.termsDate(for: module) { user.acceptTerms(for: module, at: date) }
        }
        // And the modules only `other` knows were used.
        let used = Set(other.usedModules ?? []).subtracting(usedModules ?? [])
        if !used.isEmpty { user.usedModules = used.union(usedModules ?? []).sorted() }
        return user
    }

    mutating func acceptTerms(for module: Module, at date: Date = .now) {
        switch module {
        case .jamiya: termsAcceptedAt = date
        case .lammah: lammahTermsAcceptedAt = date
        case .qattah: qattahTermsAcceptedAt = date
        }
    }

    func wantsNotifications(about topic: NotificationTopic) -> Bool {
        notificationsEnabled && !offTopics.contains(topic.rawValue)
    }

    /// Should this notification show on the phone? Every switch it belongs to must be on: a
    /// turn swap needs both "Jam'iya" and "Turn swap requests".
    /// The list behind the bell on Home always has everything.
    func wantsNotification(_ notification: AppNotification) -> Bool {
        notificationsEnabled && NotificationTopic.topics(for: notification).allSatisfy { wantsNotifications(about: $0) }
    }

    /// The topics switched off by themselves.
    var offTopics: Set<String> {
        let saved = disabledNotificationTopics ?? []
        // A choice made before each group had its own switch counts for every group.
        let older = saved.flatMap { NotificationTopic.older[$0] ?? [] }.map(\.rawValue)
        return Set(saved + older).intersection(NotificationTopic.allCases.map(\.rawValue))
    }

    /// One switch in Profile → Notifications. Turning a group on turns all its types on; turning one
    /// type off leaves its group on.
    mutating func setTopic(_ topic: NotificationTopic, on: Bool) {
        var off = offTopics
        if on {
            off.subtract([topic.rawValue] + topic.types.map(\.rawValue))
        } else {
            off.insert(topic.rawValue)
        }
        disabledNotificationTopics = off.sorted()
    }

    /// The "All notifications" switch: off silences everything, on turns every switch on.
    mutating func setAllNotifications(_ on: Bool) {
        notificationsEnabled = on
        if on { disabledNotificationTopics = [] }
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

/// The notification switches on Profile → Notifications. Jam'iya, Qattah and Lammah each have
/// a switch for the whole group, and open to show one for each type of notification they send.
enum NotificationTopic: String, CaseIterable, Identifiable, Sendable {
    // The names are saved on the profile: add new ones, never rename.
    case jamiyaUpdates, jamiyaReminders, jamiyaInvitations, swapRequests
    case qattahUpdates, qattahReminders, qattahInvitations, collectionUpdates
    case lammahUpdates, lammahReminders, lammahInvitations
    case monthlyLimit

    var id: String { rawValue }

    /// One switch for everything from that kind of group.
    static let groups: [NotificationTopic] = [.jamiyaUpdates, .qattahUpdates, .lammahUpdates]

    /// Names saved before each group had its own switch, and what they mean now.
    static let older: [String: [NotificationTopic]] = [
        "paymentReminders": [.jamiyaReminders, .qattahReminders],
        "invitations": [.jamiyaInvitations, .qattahInvitations, .lammahInvitations],
    ]

    /// Set for the three group switches only.
    var module: Module? {
        switch self {
        case .jamiyaUpdates: .jamiya
        case .qattahUpdates: .qattah
        case .lammahUpdates: .lammah
        default: nil
        }
    }

    /// The types inside a group; empty for a type.
    var types: [NotificationTopic] {
        switch self {
        case .jamiyaUpdates: [.jamiyaReminders, .jamiyaInvitations, .swapRequests]
        case .qattahUpdates: [.qattahReminders, .qattahInvitations, .collectionUpdates]
        case .lammahUpdates: [.lammahReminders, .lammahInvitations]
        default: []
        }
    }

    /// The switches a notification belongs to: its group's, and its type's if it has one.
    /// Empty for a message from the Benah team, which only "All notifications" turns off.
    static func topics(for notification: AppNotification) -> Set<NotificationTopic> {
        if DeviceNotificationContent.isFromBenahTeam(notification) { return [] }
        guard let module = notification.module, let group = groups.first(where: { $0.module == module }) else { return [] }
        var topics: Set<NotificationTopic> = [group]
        switch notification.kind {
        case .invitation, .invitationReminder, .invitationDeclined, .joinRequest, .requestApproved, .requestDeclined:
            switch module {
            case .jamiya: topics.insert(.jamiyaInvitations)
            case .qattah: topics.insert(.qattahInvitations)
            case .lammah: topics.insert(.lammahInvitations)
            }
        case .swapRequest, .swapAccepted, .swapDeclined, .swapCancelled:
            topics.insert(.swapRequests)
        case .paymentReceived where module == .qattah:
            topics.insert(.collectionUpdates)
        case .reminder:
            switch module {
            // A Jam'iya one says what it is in its event (below).
            case .jamiya: if notification.jamiyaEvent == nil { topics.insert(.jamiyaReminders) }
            case .qattah: topics.insert(.qattahReminders)
            case .lammah: topics.insert(.lammahReminders)
            }
        default: break
        }
        if notification.jamiyaEvent?.isReminder == true { topics.insert(.jamiyaReminders) }
        return topics
    }

    var title: String {
        switch self {
        case .jamiyaUpdates, .qattahUpdates, .lammahUpdates: module?.displayName ?? ""
        case .jamiyaReminders, .qattahReminders: "Payment reminders"
        case .lammahReminders: "Reminders"
        case .jamiyaInvitations: "Invitations & join requests"
        case .qattahInvitations, .lammahInvitations: "Invitations"
        case .swapRequests: "Turn swap requests"
        case .collectionUpdates: "Payments"
        case .monthlyLimit: "Monthly limit"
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

// MARK: - A person's name

/// How long a first name and a surname can be, each. In sign-up and Personal details.
enum PersonName {
    static let limit = 20

    /// Typing stops here: a longer name from before the limit keeps its letters.
    static func typingLimit(original: String = "") -> Int { max(limit, original.count) }

    /// Too long, unless it's the name they already had.
    static func isTooLong(_ name: String, original: String? = nil) -> Bool {
        let clean = name.trimmingCharacters(in: .whitespaces)
        return clean.count > limit && clean != original
    }

    static let tooLongText = "Use \(limit) characters or fewer"
}
