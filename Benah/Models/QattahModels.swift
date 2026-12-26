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
    /// Itemised: what the receipt adds on top of the item prices (service, and VAT unless
    /// it is already in the prices), shared in proportion to each person's items.
    var extras: Money = .zero
    /// Itemised: what the receipt takes off, shared in proportion like `extras`.
    var discount: Money = .zero
    /// Itemised: VAT that is already in the item prices. Only shown, never added.
    var includedVat: Money = .zero
    /// Itemised: items nobody ticked that the host left out when finalising (nobody is
    /// asked to pay for them).
    var excludedItems: [String] = []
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
    /// The line total printed on the receipt. Kept because it isn't always unit price ×
    /// quantity: 3 for 1.000 is 0.333 each. nil on older receipts.
    var total: Money? = nil

    /// Legacy, unused (kept so older app builds can still read new receipts).
    var claimedBy: [String] = []

    var lineTotal: Money { total ?? unitPrice * quantity }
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
        discount = try c.decodeIfPresent(Money.self, forKey: .discount) ?? .zero
        includedVat = try c.decodeIfPresent(Money.self, forKey: .includedVat) ?? .zero
        excludedItems = try c.decodeIfPresent([String].self, forKey: .excludedItems) ?? []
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
        total = try c.decodeIfPresent(Money.self, forKey: .total)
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

    /// Items nobody ticked (and the host hasn't left out).
    var unpickedItems: [ReceiptItem] {
        items.filter { !excludedItems.contains($0.id) && pickers(of: $0.id).isEmpty }
    }

    /// The whole bill: items, plus extras, minus the discount.
    var billTotal: Money { max(.zero, itemsTotal + extras - discount) }

    /// What the host decides for an item nobody ticked.
    enum UnclaimedChoice: Hashable, Sendable {
        /// Split between everyone.
        case everyone
        /// This person had it.
        case person(String)
        /// Nobody is charged: the host covers it.
        case leaveOut
    }

    /// Applies the host's choices to the items nobody ticked. False when an item still has
    /// no choice (someone unticked it meanwhile): then nothing should be saved.
    mutating func resolveUnclaimed(_ choices: [String: UnclaimedChoice]) -> Bool {
        for item in unpickedItems {
            switch choices[item.id] {
            case .everyone: break // an item without ticks is shared by everyone
            case .person(let id):
                guard participantIds.contains(id) else { return false }
                claims[id, default: []].append(item.id)
            case .leaveOut: excludedItems.append(item.id)
            case nil: return false
            }
        }
        return true
    }

    /// What each person owes for the receipt:
    ///  1. each item is split equally between the people who ticked it (no ticks: everyone);
    ///     items the host left out are skipped;
    ///  2. extras and the discount are shared in proportion to each person's items (a left
    ///     out item takes its part of them with it).
    /// Every participant gets an entry (0 if they had nothing), and the amounts add up
    /// exactly: leftover fils go to the largest remainders.
    func itemisedShares() -> [String: Money] {
        let mine = itemAmounts(sharingUnpicked: true)
        let base = mine.values.reduce(0, +)
        let whole = itemsTotal.fils
        guard base > 0, whole > 0 else { return mine.mapValues { _ in .zero } }
        let toShare = base == whole ? billTotal.fils : (billTotal.fils * base + whole / 2) / whole

        var shares: [String: Int] = [:]
        var remainders: [(person: String, rest: Int)] = []
        for person in participantIds {
            let exact = toShare * (mine[person] ?? 0)
            shares[person] = exact / base
            remainders.append((person, exact % base))
        }
        var left = toShare - shares.values.reduce(0, +)
        for entry in remainders.sorted(by: { $0.rest > $1.rest }) where left > 0 {
            shares[entry.person, default: 0] += 1
            left -= 1
        }
        return shares.mapValues { Money(fils: $0) }
    }

    /// While ticking: about what this person's ticks come to, with their part of the extras
    /// and discount.
    func estimate(for person: String) -> Money {
        let whole = itemsTotal.fils
        guard whole > 0 else { return .zero }
        let mine = itemAmounts(sharingUnpicked: false)[person] ?? 0
        return Money(fils: (billTotal.fils * mine + whole / 2) / whole)
    }

    /// userId → fils of the items they had, before extras and discount.
    private func itemAmounts(sharingUnpicked: Bool) -> [String: Int] {
        var fils: [String: Int] = Dictionary(uniqueKeysWithValues: participantIds.map { ($0, 0) })
        for item in items where !excludedItems.contains(item.id) {
            var people = pickers(of: item.id)
            if people.isEmpty {
                guard sharingUnpicked else { continue }
                people = participantIds
            }
            for (person, part) in zip(people, item.lineTotal.split(into: people.count)) {
                fils[person, default: 0] += part.fils
            }
        }
        return fils
    }
}
