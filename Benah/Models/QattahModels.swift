// QattahModels.swift
// Qattah = splitting a bill or collecting money.
// Kinds (from "NewQattah-ChooseType"):
//   • equal:     total ÷ people
//   • custom:    organiser types each person's amount (must add up to the total)
//   • target:    collect towards a goal amount, e.g. a gift
//   • flexible:  people give what they want; host decides or the group votes on use
//   • itemised:  scan a receipt, everyone ticks the items they had, the host finalises
//                (shares worked out from the ticks) and then everyone pays like a custom split
//
// Firestore path:
//   qattahs/{qattahId} → Qattah

import Foundation

struct Qattah: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case equal, custom, target, flexible, itemised }
    enum Status: String, Codable, Sendable {
        case open
        /// Host closed the collection.
        case closed
        /// Flexible collection: group is voting on what to do with the money.
        case voting
        /// Itemised bill checked and final.
        case finalised
    }

    var id: String
    var title: String
    var kind: Kind
    var hostId: String
    var participantIds: [String]
    var status: Status = .open
    var total: Money = .zero
    /// For target collections.
    var target: Money?
    /// userId → what that person owes (equal / custom / itemised).
    var shares: [String: Money] = [:]
    /// userId → what that person has paid so far.
    var paid: [String: Money] = [:]
    /// Receipt lines for itemised bills.
    var items: [ReceiptItem] = []
    /// Itemised: VAT, service charge… from the receipt, shared in proportion to each
    /// person's items.
    var extras: Money = .zero
    /// Itemised: userId → ids of the items that person ticked. Each person changes only
    /// their own entry (the rules check it).
    var claims: [String: [String]] = [:]
    /// Options + votes for flexible collections.
    var voteOptions: [String] = []
    var votes: [String: Int] = [:]
    var linkedLammahId: String?
    /// The receipt (payments/{id}) saved with the latest payment. The rules use it to check
    /// that a member's `paid` only goes up together with a receipt for exactly that amount.
    var lastPaymentId: String?
    /// When the host last reminded unpaid members (once an hour at most; the rules check it).
    var lastRemindedAt: Date?
    /// People who removed this (finished) Qattah from their own list. It stays for
    /// everyone else, and its payments stay in their history.
    var hiddenFor: [String] = []
    var createdAt: Date = .now

    var collected: Money { paid.values.reduce(.zero, +) }

    func hasPaid(_ userId: String) -> Bool {
        guard let share = shares[userId] else { return (paid[userId] ?? .zero) > .zero }
        return (paid[userId] ?? .zero) >= share
    }

    /// The most a Qattah can collect, and the most one payment can be. Stops a slip like
    /// 9999999 (the rules check it too).
    static let maximum = Money(dinars: 10_000)

    /// How long the host waits between two reminders.
    static let reminderGap: TimeInterval = 60 * 60

    /// When the host may remind again; nil = now.
    func nextReminder(now: Date = .now) -> Date? {
        guard let last = lastRemindedAt else { return nil }
        let next = last.addingTimeInterval(Self.reminderGap)
        return next > now ? next : nil
    }

    /// Everyone has paid what they owe (target: the goal is reached). Flexible
    /// collections are never "settled": the host closes them.
    var isSettled: Bool {
        switch kind {
        case .equal, .custom, .itemised:
            let owing = shares.filter { $0.value > .zero }
            return !owing.isEmpty && owing.keys.allSatisfy(hasPaid)
        case .target:
            guard let target, target > .zero else { return false }
            return collected >= target
        case .flexible:
            return false
        }
    }

    /// Closed, finalised, or everyone has paid (the host's app then closes it).
    var isFinished: Bool { status == .closed || status == .finalised || isSettled }

    /// For custom splits: do the shares add up to the total?
    var isBalanced: Bool { shares.values.reduce(.zero, +) == total }
}

/// One line of a scanned receipt. Who had it is kept in `Qattah.claims`.
struct ReceiptItem: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var unitPrice: Money
    var quantity: Int = 1

    /// Legacy, unused (kept so older app builds can still read new receipts).
    var claimedBy: [String] = []

    var lineTotal: Money { unitPrice * quantity }
}

// MARK: - Reading older documents

extension Qattah {
    /// Older Qattahs in Firestore don't have the newer fields (extras, claims…).
    /// The default decoder would fail on a missing key and the Qattah would vanish,
    /// so every field with a default value falls back to it.
    /// (Written in an extension so the memberwise init stays.)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(Kind.self, forKey: .kind)
        hostId = try c.decode(String.self, forKey: .hostId)
        participantIds = try c.decode([String].self, forKey: .participantIds)
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .open
        total = try c.decodeIfPresent(Money.self, forKey: .total) ?? .zero
        target = try c.decodeIfPresent(Money.self, forKey: .target)
        shares = try c.decodeIfPresent([String: Money].self, forKey: .shares) ?? [:]
        paid = try c.decodeIfPresent([String: Money].self, forKey: .paid) ?? [:]
        items = try c.decodeIfPresent([ReceiptItem].self, forKey: .items) ?? []
        extras = try c.decodeIfPresent(Money.self, forKey: .extras) ?? .zero
        claims = try c.decodeIfPresent([String: [String]].self, forKey: .claims) ?? [:]
        voteOptions = try c.decodeIfPresent([String].self, forKey: .voteOptions) ?? []
        votes = try c.decodeIfPresent([String: Int].self, forKey: .votes) ?? [:]
        linkedLammahId = try c.decodeIfPresent(String.self, forKey: .linkedLammahId)
        lastPaymentId = try c.decodeIfPresent(String.self, forKey: .lastPaymentId)
        lastRemindedAt = try c.decodeIfPresent(Date.self, forKey: .lastRemindedAt)
        hiddenFor = try c.decodeIfPresent([String].self, forKey: .hiddenFor) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
    }
}

extension ReceiptItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        unitPrice = try c.decode(Money.self, forKey: .unitPrice)
        quantity = try c.decodeIfPresent(Int.self, forKey: .quantity) ?? 1
        claimedBy = try c.decodeIfPresent([String].self, forKey: .claimedBy) ?? []
    }
}

// MARK: - Receipt bills (itemised)

extension Qattah {
    /// Itemised and not finalised yet: people are still ticking their items.
    var isPicking: Bool { kind == .itemised && shares.isEmpty }

    /// The people who ticked this item (in the Qattah's order).
    func pickers(of itemId: String) -> [String] {
        participantIds.filter { claims[$0, default: []].contains(itemId) }
    }

    var itemsTotal: Money { items.reduce(.zero) { $0 + $1.lineTotal } }

    /// Items nobody ticked.
    var unpickedItems: [ReceiptItem] { items.filter { pickers(of: $0.id).isEmpty } }

    /// What each person owes for the receipt:
    ///  1. each item is split equally between the people who ticked it (nobody ticked it:
    ///     everyone shares it, unless `includeUnpicked` is false, e.g. for an estimate);
    ///  2. `extras` (VAT, service) is shared in proportion to each person's items.
    /// Every participant gets an entry (0 if they had nothing), and the amounts add up
    /// exactly to the items plus extras: leftover fils go to the largest remainders.
    func itemisedShares(includeUnpicked: Bool = true) -> [String: Money] {
        var fils: [String: Int] = Dictionary(uniqueKeysWithValues: participantIds.map { ($0, 0) })
        for item in items {
            var people = pickers(of: item.id)
            if people.isEmpty {
                guard includeUnpicked else { continue }
                people = participantIds
            }
            for (person, part) in zip(people, item.lineTotal.split(into: people.count)) {
                fils[person, default: 0] += part.fils
            }
        }
        let base = fils.values.reduce(0, +)
        if extras.fils > 0, base > 0 {
            var given = 0
            var remainders: [(person: String, rest: Int)] = []
            for person in participantIds {
                let exact = extras.fils * (fils[person] ?? 0)
                fils[person, default: 0] += exact / base
                given += exact / base
                remainders.append((person, exact % base))
            }
            var left = extras.fils - given
            for entry in remainders.sorted(by: { $0.rest > $1.rest }) where left > 0 {
                fils[entry.person, default: 0] += 1
                left -= 1
            }
        }
        return fils.mapValues { Money(fils: $0) }
    }
}
