// ActivityModels.swift
// Things that happen around the groups: notifications, payments and reports.
//
// Firestore paths:
//   users/{userId}/notifications/{id} → AppNotification
//   payments/{id}                     → PaymentRecord
//   reports/{id}                      → Report
//   admins/{userId}                   → (exists = this user is staff)

import Foundation

struct AppNotification: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case joinRequest, requestApproved, requestDeclined, invitation, invitationDeclined
        case paymentDue, paymentReceived, reminder
        case swapRequest, swapAccepted, swapDeclined
        /// Host nudged an invited member (at most once every 30 minutes, enforced by the rules).
        case invitationReminder
        /// The asker withdrew a swap request.
        case swapCancelled
        case voteOpen, voteResults, planConfirmed
        case accountLimited, accountRestored, general
    }

    var id: String
    var kind: Kind
    /// nil for account-level notifications.
    var module: Module?
    var title: String
    var body: String
    var groupId: String?
    /// e.g. the joinRequest id this notification is about.
    var referenceId: String?
    var isRead: Bool = false
    var createdAt: Date = .now
    /// Who sent it (the rules check it's the signed-in sender).
    var fromUserId: String? = nil
    /// What happened in a Jam'iya (JamiyaEvent), so the phone knows how to announce it without
    /// reading the title. Text, not the enum: an app that doesn't know a value still shows the notification.
    var event: String? = nil
}

/// What a Jam'iya notification is about. Most important first: when many arrive at once, the
/// first ones are announced. The names are saved in Firestore: add new ones, never rename.
enum JamiyaEvent: String, CaseIterable, Sendable {
    /// Someone recorded a payment to me, or I haven't answered it yet.
    case paymentToCheck
    case paymentNotReceived
    /// My payment is late (the phone also has its own reminder for this).
    case paymentLate
    /// Someone covered me, a new debt, one forgiven or cancelled out.
    case debt
    case paymentConfirmed
    case roundStarted, started, completed
    /// The host: two members swapped turns.
    case turnsChanged
    /// The host, or the person I owe, tapped Remind.
    case paymentReminder, debtReminder
    /// The automatic one, once a week (the phone also has its own).
    case weeklyDebtReminder
    /// Before it starts. The member: removed, cancelled, a new start date. The host: joined, left, declined.
    case removed, cancelled, startDateChanged, memberLeft, memberJoined, invitationDeclined

    /// Covered by the "Payment reminders" switch in Preferences.
    var isReminder: Bool {
        switch self {
        case .paymentLate, .paymentReminder, .debtReminder, .weeklyDebtReminder: true
        default: false
        }
    }

    /// The banner's first line. The notification's own title goes under it.
    var headline: String {
        switch self {
        case .paymentToCheck: "Payment to check"
        case .paymentNotReceived: "Payment not received"
        case .paymentLate, .paymentReminder: "Payment reminder"
        case .debt: "Debt update"
        case .paymentConfirmed: "Payment confirmed"
        case .roundStarted: "Round started"
        case .started: "Jam'iya started"
        case .completed: "Jam'iya complete"
        case .turnsChanged: "Turns changed"
        case .debtReminder, .weeklyDebtReminder: "Debt reminder"
        case .removed: "Removed from Jam'iya"
        case .cancelled: "Jam'iya cancelled"
        case .startDateChanged: "New start date"
        case .memberLeft: "Member left"
        case .memberJoined: "New member"
        case .invitationDeclined: "Invitation declined"
        }
    }
}

extension AppNotification {
    var jamiyaEvent: JamiyaEvent? { module == .jamiya ? event.flatMap(JamiyaEvent.init(rawValue:)) : nil }
}

/// When the host last reminded an invited member: jamiyas/{id}/inviteReminders/{memberId}.
/// `lastSentAt` is the server's clock; the rules allow the next one 30 minutes later.
struct InviteReminder: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var lastSentAt: Date
    var sentBy: String
}

/// When a member was last reminded to pay: jamiyas/{id}/paymentReminders/{memberId}. The host and
/// whoever is owed share it, so the member gets one an hour at most. Server time, like above.
struct PaymentReminder: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var lastSentAt: Date
    var sentBy: String
    /// The round it's about, so the rules can check that the sender is owed for it.
    var round: Int
    /// The payment that covered this member, when the sender is owed because of that.
    var coverId: String? = nil
}

/// One signed-in device: users/{uid}/devices/{deviceId}. Several per account.
/// `pushToken` stays nil until remote push is turned on (paid Apple account + APNs key,
/// see docs/remote-push). Removed when the person signs out on that device.
struct RegisteredDevice: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var platform: String = "ios"
    var pushToken: String? = nil
    var notificationsAllowed: Bool = false
    var appVersion: String = ""
    var updatedAt: Date = .now
}

/// A payment. Payments are SIMULATED: no real money moves (see README).
/// It is still saved, so everyone in the group sees who has paid.
struct PaymentRecord: Codable, Identifiable, Hashable, Sendable {
    /// `cash`: paid outside the app, recorded by the Qattah host ("Mark paid").
    enum Method: String, Codable, CaseIterable, Sendable { case applePay, benefitPay, card, cash, bankTransfer }
    enum Status: String, Codable, Sendable { case processing, succeeded, failed }

    var id: String
    var payerId: String
    var amount: Money
    var method: Method
    var module: Module
    var groupId: String
    /// Jam'iya round number, if relevant.
    var round: Int?
    var status: Status = .processing
    var createdAt: Date = .now
    /// A Qattah payment: the host who got it (the payer is the member who paid them).
    var recordedBy: String? = nil
    /// Paid outside Benah: the BenefitPay or bank reference the payer typed.
    var reference: String? = nil
    /// A small photo of the payment (base64 JPEG), kept with the record.
    var screenshotBase64: String? = nil
}

/// "Report a problem" from the group menu, handled by an administrator.
struct Report: Codable, Identifiable, Hashable, Sendable {
    enum Status: String, Codable, Sendable { case open, resolved }
    enum Outcome: String, Codable, Sendable {
        /// "No action needed"
        case noAction
        /// "Send a warning"
        case warning
        /// "Escalate / restrict account"
        case restrict
    }

    var id: String
    var reporterId: String
    var reporterName: String
    var module: Module?
    var groupId: String?
    var groupName: String?
    /// The member the report is about (if any).
    var aboutUserId: String?
    var aboutName: String?
    /// The Jam'iya payment it's about, when it was opened from one (see `id(forPayment:)`).
    var paymentId: String? = nil
    var reason: String
    var details: String = ""
    /// The admin who took the report (X2), so two admins don't work on the same one.
    var handlerId: String? = nil
    var handlerName: String? = nil
    /// The admin who resolved it.
    var resolvedById: String? = nil
    var resolvedByName: String? = nil
    var status: Status = .open
    var outcome: Outcome?
    var adminNote: String?
    var createdAt: Date = .now
    var resolvedAt: Date?
    /// For "Ask a question": the team's answer, and when it was written.
    var reply: String?
    var repliedAt: Date?
    /// true when this is a question from Profile → Q&A (not a problem report).
    var isQuestion: Bool?
    /// A payment report: when an admin asked the host to check the payment (once per report).
    var hostRemindedAt: Date? = nil

    /// A payment's first report by each person has this fixed id: the security rules look it up
    /// to let the admin who took it see the payment's proof and answer it.
    static func id(forPayment paymentId: String, by reporterId: String) -> String { "\(paymentId)_\(reporterId)" }
    /// Their second report about it has one too (31 Dec): the first can be closed while the payment
    /// waits, and then the receiver says it didn't arrive.
    static func secondId(forPayment paymentId: String, by reporterId: String) -> String { "\(paymentId)_\(reporterId)_2" }
    var isLinkedToPayment: Bool {
        guard let paymentId else { return false }
        return [Self.id(forPayment: paymentId, by: reporterId), Self.secondId(forPayment: paymentId, by: reporterId)].contains(id)
    }
}
