// JamiyaModels.swift
// Jam'iya = a rotating savings group. Every member pays the same amount each
// month; each month one member (in turn order) receives the whole pot.
//
// Firestore paths:
//   jamiyas/{jamiyaId}                         → Jamiya
//   jamiyas/{jamiyaId}/swapRequests/{id}       → SwapRequest
//   joinRequests/{id}                          → JoinRequest (shared with Lammah/Qattah)

import Foundation

struct Jamiya: Codable, Identifiable, Hashable, Sendable {
    enum Status: String, Codable, Sendable {
        /// Created, inviting people, choosing turns.
        case waiting
        /// Rounds are running.
        case active
        case completed
    }

    var id: String
    var name: String
    var description: String = ""
    var hostId: String
    /// Everyone in the group, host included. Used by queries ("my Jam'iyas").
    var memberIds: [String]
    var memberCount: Int
    var monthlyContribution: Money
    var status: Status = .waiting
    /// 6-character code people type to join, e.g. "FAM482".
    var joinCode: String
    var startDate: Date?
    /// Turn order: userId → turn number (1 = receives the pot first).
    var turns: [String: Int] = [:]
    /// 1-based round currently running (only when active).
    var currentRound: Int = 0
    /// Older Jam'iyas only: userId → true when paid in the round `ledgerStart`.
    /// New payments are in `payments`.
    var paidThisRound: [String: Bool] = [:]
    var createdAt: Date = .now
    /// People the host invited who haven't accepted yet. They are already in
    /// `memberIds` (so they can see the invitation), but haven't joined.
    /// Optional so older documents without this field still load.
    var invitedIds: [String]? = nil
    /// The round whose "due tomorrow" reminder was already sent (so it goes out once).
    var remindedRound: Int? = nil
    /// The round whose "missed payment" notices were already sent.
    var lateNoticeRound: Int? = nil
    /// Payments sent, confirmed or rejected, and debts forgiven: payment id → payment.
    /// Who owes what is worked out from these (see JamiyaLedger).
    var payments: [String: JamiyaPayment]? = nil
    /// The payment the last save added or answered (the security rules check that only it changed).
    var paymentEdited: String? = nil
    /// The request (swapRequests id) that a turn was last given away for, so the rules can check it.
    var turnRequest: String? = nil
    /// The report an admin last changed this Jam'iya from (the security rules check it).
    var adminReportId: String? = nil
    /// The first round whose payments are recorded. 1, except for a Jam'iya that was already
    /// running when this was added (nil until it moves to its next round).
    var ledgerStart: Int? = nil
    /// When each member accepted this Jam'iya's rules.
    var rulesAccepted: [String: Date]? = nil
    /// The last late or debt notice sent, e.g. "2.late.1" (so each goes out once).
    var noticeKey: String? = nil
    /// The week whose "you still owe" reminders were sent.
    var debtNoticeWeek: Int? = nil
    /// The last reminder sent to answer a payment: payment id → which day's (1 to 3).
    var answerReminders: [String: Int]? = nil

    /// The pot one member receives each month.
    var payout: Money { monthlyContribution * memberCount }
    /// Only to show it: see `Money.shownPayout`. Payments, debts and records use `payout`.
    var shownPayout: Money { payout.shownPayout(members: memberCount) }

    /// Who receives the pot in the given round.
    func recipient(ofRound round: Int) -> String? {
        turns.first { $0.value == round }?.key
    }

    var isFull: Bool { memberIds.count >= memberCount }
}

struct SwapRequest: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Swap with one chosen member.
        case direct
        /// Ask several members; the first who accepts swaps.
        case group
    }
    enum Status: String, Codable, Sendable { case pending, accepted, declined, cancelled }

    var id: String
    var fromUserId: String
    var toUserIds: [String]
    var kind: Kind
    var status: Status = .pending
    var acceptedBy: String?
    var createdAt: Date = .now
    /// Note from the person asking, e.g. "My tuition payment moved to April".
    var message: String? = nil
    /// The asker's round when the request was sent. Nil on a direct request with a `toRound`:
    /// the asker has no turn yet and asks for that month (see `asksForTurn`).
    var fromRound: Int? = nil
    /// Direct requests: the other member's round when it was sent. If either round has
    /// changed since, the request is no longer valid and can't be accepted.
    var toRound: Int? = nil
    /// Closed because the turns it was about changed (shown as "no longer valid").
    var invalidated: Bool? = nil
    /// Group requests: true = wants a later turn, false = an earlier one.
    var wantsLater: Bool? = nil
    /// Group requests: members who said yes (the asker then picks one) or no.
    var acceptedIds: [String]? = nil
    var declinedIds: [String]? = nil

    /// Someone without a turn asks for this month. If its owner agrees, they pick a free one instead.
    var asksForTurn: Bool { kind == .direct && fromRound == nil && toRound != nil }
}

/// Someone asking to join a Jam'iya / Lammah / Qattah with a code.
struct JoinRequest: Codable, Identifiable, Hashable, Sendable {
    enum Status: String, Codable, Sendable { case pending, approved, declined }

    var id: String
    var module: Module
    var groupId: String
    var groupName: String
    var hostId: String
    var requesterId: String
    var requesterName: String
    var status: Status = .pending
    var createdAt: Date = .now
}
