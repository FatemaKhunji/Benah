// QattahModels.swift
// Qattah = splitting a bill or collecting money.
// Kinds (from "NewQattah-ChooseType"):
//   • equal:     total ÷ people
//   • custom:    organiser types each person's amount (must add up to the total)
//   • target:    collect towards a goal amount, e.g. a gift
//   • flexible:  people give what they want; host decides or the group votes on use
//   • itemised:  scan a receipt; each person chooses what they had (and how many) and
//                pays for it straight away. The host paid the bill, so they only confirm.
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
    /// Collections: people who haven't accepted yet (they are in `participantIds` too, so
    /// they can open the invitation). See QattahPeople.swift.
    var invitedIds: [String] = []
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
    /// Itemised: userId → (item id → how much of it they had). Counted in parts of one
    /// piece (`ReceiptItem.partsPerPiece`), so a shared pizza can be ½ or ⅓ each.
    /// Saved together with the payment.
    var picks: [String: [String: Int]] = [:]
    /// Older receipts only: userId → ids of the items that person ticked (`picks` now).
    var claims: [String: [String]] = [:]
    /// Options + votes for flexible collections.
    var voteOptions: [String] = []
    var votes: [String: Int] = [:]
    var linkedLammahId: String?
    /// Anyone with it can join, e.g. "Q-7K2Q9". Collections and pick-your-items receipts only;
    /// nil on others and on older ones. See QattahJoining.swift.
    var joinCode: String?
    /// The receipt (payments/{id}) saved with the latest payment. The rules use it to check
    /// that a member's `paid` only goes up together with a receipt for exactly that amount.
    var lastPaymentId: String?
    /// The report an admin last changed this Qattah from (the security rules check it).
    var adminReportId: String?
    /// Payments members recorded for the host to check (equal, custom, target, flexible).
    /// A payment only counts, and raises `paid`, once the host confirms it. nil on older Qattahs.
    var payments: [String: QattahPayment]? = nil
    /// The one payment the last save changed (the rules check that only that one did).
    var paymentEdited: String? = nil
    /// When the host last reminded unpaid members (once an hour at most; the rules check it).
    var lastRemindedAt: Date?
    /// When the host last asked the people who paid if it can be closed; nil = not asked,
    /// or somebody said no.
    var closeRequestedAt: Date?
    /// Those who agreed to close it. The rules let each person add only themselves.
    var closeApprovals: [String] = []
    /// People who removed this (finished) Qattah from their own list. It stays for
    /// everyone else, and its payments stay in their history.
    var hiddenFor: [String] = []
    /// Collections: people who left. They stay in `participantIds`, so what they gave, their
    /// payment records and the totals stay right. See QattahPeople.swift.
    var leftIds: [String] = []
    /// Collections: people who don't want their amount shown in the list of participants.
    var hiddenAmountIds: [String] = []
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
            // A receipt: every piece must be chosen too.
            guard !isPicking || itemsLeft.isEmpty else { return false }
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

// MARK: - Closing (people who paid must agree first)

extension Qattah {
    /// Who paid and hasn't agreed to close it yet. Empty = the host can close it.
    /// Nobody is asked once everything is paid: it then closes by itself. A flexible
    /// collection never asks: it has no goal to reach, so the host ends it when they like.
    var stillToAgree: [String] {
        guard kind != .flexible, !isSettled else { return [] }
        return currentIds.filter {
            $0 != hostId && (paid[$0] ?? .zero) > .zero && !closeApprovals.contains($0)
        }
    }

    /// The host asked, and everyone who paid said yes: it closes by itself.
    var everyoneAgreedToClose: Bool {
        status == .open && kind != .flexible && closeRequestedAt != nil
            && !closeApprovals.isEmpty && stillToAgree.isEmpty
    }

    /// The host asked, and this person's answer is missing.
    func mustAnswerClose(_ userId: String) -> Bool {
        status == .open && closeRequestedAt != nil && stillToAgree.contains(userId)
    }

    /// When the host may ask again (once an hour, like reminders); nil = now.
    func nextCloseRequest(now: Date = .now) -> Date? {
        guard let asked = closeRequestedAt else { return nil }
        let next = asked.addingTimeInterval(Self.reminderGap)
        return next > now ? next : nil
    }

    enum CloseError: LocalizedError, Equatable {
        case needsAgreement, alreadyClosed, notAsked, paymentsWaiting
        var errorDescription: String? {
            switch self {
            case .paymentsWaiting: "A payment is waiting for you to check. Answer it first."
            case .needsAgreement: "Someone has paid, so they need to agree before you close it."
            case .alreadyClosed: "This Qattah is already closed."
            case .notAsked: "There's nothing to answer any more."
            }
        }
    }

    mutating func close() throws {
        guard status == .open else { throw CloseError.alreadyClosed }
        guard waitingPayments.isEmpty else { throw CloseError.paymentsWaiting }
        guard stillToAgree.isEmpty else { throw CloseError.needsAgreement }
        status = .closed
    }

    mutating func askToClose(now: Date = .now) throws {
        guard status == .open else { throw CloseError.alreadyClosed }
        closeRequestedAt = now
    }

    /// Yes is remembered, and the last yes closes it (`closing` false: only remember it).
    /// One no ends the request: the host has to ask everyone again.
    mutating func answerClose(_ agrees: Bool, by userId: String, closing: Bool = true) throws {
        guard mustAnswerClose(userId) else { throw CloseError.notAsked }
        if agrees {
            closeApprovals.append(userId)
            if closing, everyoneAgreedToClose { status = .closed }
        } else {
            closeRequestedAt = nil
            closeApprovals = []
        }
    }
}

// MARK: - Progress (the Qattah home cards)

extension Qattah {
    var isCollection: Bool { kind == .target || kind == .flexible }

    /// Everyone the progress is about: people who owe something, or everyone in it when
    /// amounts aren't fixed (collections, and receipts still being chosen).
    var peopleCounted: [String] {
        if isCollection || isPicking { return joinedIds }
        return participantIds.filter { (shares[$0] ?? .zero) > .zero }
    }

    /// Those of them who paid (collections: gave something).
    var peopleDone: [String] {
        peopleCounted.filter { isCollection ? (paid[$0] ?? .zero) > .zero : hasPaid($0) }
    }

    /// "2 of 4 paid", "3 of 8 contributed".
    var peopleText: String {
        "\(peopleDone.count) of \(peopleCounted.count) \(isCollection ? "contributed" : "paid")"
    }

    /// How much of the total (or target) is collected, 0–100. nil when there is no goal.
    /// Rounded down, so 100 means really everything.
    var fundedPercent: Int? {
        guard kind != .flexible else { return nil }
        let goal = (kind == .target ? target : total) ?? .zero
        guard goal > .zero else { return nil }
        return min(100, collected.fils * 100 / goal.fils)
    }
}

/// One line of a scanned receipt. Who had it is kept in `Qattah.picks`.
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

    /// One piece can be shared: 2520 parts divide evenly between 2 to 10 people.
    /// Saved in every `picks`, so it must never change.
    static let partsPerPiece = 2520
    var parts: Int { quantity * Self.partsPerPiece }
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
        invitedIds = try c.decodeIfPresent([String].self, forKey: .invitedIds) ?? []
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .open
        total = try c.decodeIfPresent(Money.self, forKey: .total) ?? .zero
        target = try c.decodeIfPresent(Money.self, forKey: .target)
        shares = try c.decodeIfPresent([String: Money].self, forKey: .shares) ?? [:]
        paid = try c.decodeIfPresent([String: Money].self, forKey: .paid) ?? [:]
        items = try c.decodeIfPresent([ReceiptItem].self, forKey: .items) ?? []
        extras = try c.decodeIfPresent(Money.self, forKey: .extras) ?? .zero
        discount = try c.decodeIfPresent(Money.self, forKey: .discount) ?? .zero
        includedVat = try c.decodeIfPresent(Money.self, forKey: .includedVat) ?? .zero
        picks = try c.decodeIfPresent([String: [String: Int]].self, forKey: .picks) ?? [:]
        claims = try c.decodeIfPresent([String: [String]].self, forKey: .claims) ?? [:]
        voteOptions = try c.decodeIfPresent([String].self, forKey: .voteOptions) ?? []
        votes = try c.decodeIfPresent([String: Int].self, forKey: .votes) ?? [:]
        linkedLammahId = try c.decodeIfPresent(String.self, forKey: .linkedLammahId)
        joinCode = try c.decodeIfPresent(String.self, forKey: .joinCode)
        payments = try c.decodeIfPresent([String: QattahPayment].self, forKey: .payments)
        paymentEdited = try c.decodeIfPresent(String.self, forKey: .paymentEdited)
        lastPaymentId = try c.decodeIfPresent(String.self, forKey: .lastPaymentId)
        lastRemindedAt = try c.decodeIfPresent(Date.self, forKey: .lastRemindedAt)
        closeRequestedAt = try c.decodeIfPresent(Date.self, forKey: .closeRequestedAt)
        closeApprovals = try c.decodeIfPresent([String].self, forKey: .closeApprovals) ?? []
        hiddenFor = try c.decodeIfPresent([String].self, forKey: .hiddenFor) ?? []
        leftIds = try c.decodeIfPresent([String].self, forKey: .leftIds) ?? []
        hiddenAmountIds = try c.decodeIfPresent([String].self, forKey: .hiddenAmountIds) ?? []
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
    /// People choose and pay by themselves. False only for older receipts the host
    /// finalised: those have shares but no `picks`.
    var isPicking: Bool { kind == .itemised && (shares.isEmpty || !picks.isEmpty) }

    var itemsTotal: Money { items.reduce(.zero) { $0 + $1.lineTotal } }

    /// The whole bill: items, plus extras, minus the discount.
    var billTotal: Money { max(.zero, itemsTotal + extras - discount) }

    /// How much of an item this person chose, in parts.
    func parts(of item: ReceiptItem, by userId: String) -> Int { picks[userId]?[item.id] ?? 0 }

    /// How much of an item is still free, in parts (`besides`: as if this person had none).
    func partsLeft(of item: ReceiptItem, besides userId: String? = nil) -> Int {
        let taken = picks.reduce(0) { $1.key == userId ? $0 : $0 + ($1.value[item.id] ?? 0) }
        return max(0, item.parts - taken)
    }

    /// Items with something nobody has chosen yet.
    var itemsLeft: [ReceiptItem] { items.filter { partsLeft(of: $0) > 0 } }

    /// What nobody has chosen yet comes to, with its part of the extras and discount.
    var amountLeft: Money {
        price(of: Dictionary(uniqueKeysWithValues: itemsLeft.map { ($0.id, partsLeft(of: $0)) }))
    }

    /// The people who had this item (in the Qattah's order).
    func pickers(of item: ReceiptItem) -> [String] {
        participantIds.filter {
            isPicking ? parts(of: item, by: $0) > 0 : claims[$0, default: []].contains(item.id)
        }
    }

    /// The price of a choice: its part of each line, then its part of extras and discount.
    private func price(of choice: [String: Int]) -> Money {
        let whole = itemsTotal.fils
        guard whole > 0 else { return .zero }
        let mine = items.reduce(0) { sum, item in
            sum + (item.lineTotal.fils * (choice[item.id] ?? 0) + item.parts / 2) / item.parts
        }
        return Money(fils: (billTotal.fils * mine + whole / 2) / whole)
    }

    enum ChoiceError: LocalizedError, Equatable {
        case nothingChosen, notEnoughLeft(String), alreadyPaid
        var errorDescription: String? {
            switch self {
            case .nothingChosen: "Choose what you had first."
            case .notEnoughLeft(let name): "Someone just chose \(name). Check what's left and try again."
            case .alreadyPaid: "You've already paid for these items, so they can't be removed."
            }
        }
    }

    /// Records what this person had and returns what they still have to pay for it.
    /// (`paid` is not touched: that happens with the receipt.) Members can add more later
    /// but not take back what they paid for; the host can change theirs.
    mutating func choose(_ choice: [String: Int], by userId: String) throws -> Money {
        let choice = choice.filter { $0.value > 0 }
        let isHost = userId == hostId
        for item in items {
            let wanted = choice[item.id] ?? 0
            if wanted > partsLeft(of: item, besides: userId) { throw ChoiceError.notEnoughLeft(item.name) }
            if !isHost, wanted < parts(of: item, by: userId) { throw ChoiceError.alreadyPaid }
        }
        if choice.isEmpty {
            guard isHost, picks[userId] != nil else { throw ChoiceError.nothingChosen }
            picks[userId] = nil
            shares[userId] = nil
            return .zero
        }
        picks[userId] = choice
        shares[userId] = nil
        // Whoever takes the last piece pays what's left of the bill, so it adds up to the fils.
        let share = itemsLeft.isEmpty ? billTotal - shares.values.reduce(.zero, +) : price(of: choice)
        shares[userId] = max(.zero, share)
        return max(.zero, share - (paid[userId] ?? .zero))
    }
}

extension ReceiptItem {
    /// A whole piece → "1", one and a half → "1½", a third → "⅓", a seventh → "1/7".
    static func text(parts: Int) -> String {
        let whole = parts / partsPerPiece, rest = parts % partsPerPiece
        guard rest > 0 else { return "\(whole)" }
        var (a, b) = (partsPerPiece, rest)
        while b > 0 { (a, b) = (b, a % b) }
        let plain = "\(rest / a)/\(partsPerPiece / a)"
        let short = ["1/2": "½", "1/3": "⅓", "2/3": "⅔", "1/4": "¼", "3/4": "¾", "1/5": "⅕", "1/6": "⅙", "1/8": "⅛"]
        guard whole > 0 else { return short[plain] ?? plain }
        return short[plain].map { "\(whole)\($0)" } ?? "\(whole) \(plain)"
    }
}


// MARK: - Payments the host checks

/// One payment a member recorded in a Qattah: it waits for the host's answer, like a Jam'iya
/// payment. The reference and screenshot are kept apart (`QattahPaymentProof`).
/// Firestore path: qattahs/{qattahId} → payments.{id}
struct QattahPayment: Codable, Identifiable, Hashable, Sendable {
    enum Status: String, Codable, Sendable { case sent, confirmed, rejected }

    var id: String
    var payerId: String
    var amount: Money
    var method: PaymentRecord.Method
    var status: Status = .sent
    var sentAt: Date
    var answeredAt: Date? = nil
    /// The host, or the admin who decided it from a report.
    var answeredBy: String? = nil
    /// A reference or screenshot was saved with it.
    var hasProof: Bool = false
}

/// qattahs/{qattahId}/paymentProofs/{paymentId}: read only by the payer and the host.
struct QattahPaymentProof: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var payerId: String
    var reference: String
    /// A small JPEG as base64 text (a Firestore document holds up to 1 MB).
    var imageBase64: String?
    var createdAt: Date = .now
}

extension Qattah {
    /// Payments sent and not answered yet, oldest first.
    var waitingPayments: [QattahPayment] {
        (payments ?? [:]).values.filter { $0.status == .sent }.sorted { $0.sentAt < $1.sentAt }
    }

    /// The payment this person sent that the host hasn't answered yet.
    func waitingPayment(of userId: String) -> QattahPayment? {
        waitingPayments.first { $0.payerId == userId }
    }

    /// This person's last payment, if the host said it did not arrive and nothing was sent since.
    func refusedPayment(of userId: String) -> QattahPayment? {
        let mine = (payments ?? [:]).values.filter { $0.payerId == userId }.sorted { $0.sentAt < $1.sentAt }
        guard let last = mine.last, last.status == .rejected else { return nil }
        return last
    }

    /// What this person still has to pay or record: their share, less what counts and what is
    /// waiting for the host's answer.
    func stillToRecord(_ userId: String) -> Money {
        guard let share = shares[userId] else { return .zero }
        let left = share - (paid[userId] ?? .zero) - (waitingPayment(of: userId)?.amount ?? .zero)
        return left > .zero ? left : .zero
    }
}

// MARK: - Changing a wrong answer (31 Dec: the admin who took a report about the payment)

extension Qattah {
    /// Answered by an admin, through a report. That answer is final.
    func decidedByBenah(_ payment: QattahPayment) -> Bool {
        payment.status != .sent && payment.answeredBy.map { $0 != hostId } ?? false
    }

    /// Something this person recorded after it that waits or counts. Then the older one can't become
    /// "received" any more: the same money would count twice.
    func newerPayment(than payment: QattahPayment) -> QattahPayment? {
        (payments ?? [:]).values.first {
            $0.id != payment.id && $0.payerId == payment.payerId && $0.status != .rejected && $0.sentAt > payment.sentAt
        }
    }

    /// Whether this amount still fits in what they owe. A collection has no share, so it always does.
    func fits(_ payment: QattahPayment) -> Bool {
        shares[payment.payerId].map { (paid[payment.payerId] ?? .zero) + payment.amount <= $0 } ?? true
    }

    /// What the admin who took a report by `reporter` can make of the payment: any answer while it
    /// has none, either one after the host said it didn't arrive ("not received" then stays, as
    /// Benah's decision), and "not received" after the host confirmed it, only when the host reported it themselves.
    func canMark(_ payment: QattahPayment, received: Bool, admin: String, reporter: String?) -> Bool {
        guard ![hostId, payment.payerId].contains(admin) else { return false }
        switch payment.status {
        case .sent: return true
        case .rejected:
            return !decidedByBenah(payment) && newerPayment(than: payment) == nil
                && participantIds.contains(payment.payerId) && fits(payment)
        case .confirmed:
            return !received && reporter == hostId && !decidedByBenah(payment)
                && (paid[payment.payerId] ?? .zero) >= payment.amount
        }
    }

    /// Payments of theirs that count as paid, as receipts, when the host can't find the saved one
    /// (an admin's older answer saved it in the admin's name).
    func confirmedPayments(of userId: String, notIn receipts: [PaymentRecord]) -> [PaymentRecord] {
        (payments ?? [:]).values
            .filter { p in p.payerId == userId && p.status == .confirmed && !receipts.contains { $0.id == p.id } }
            .map { PaymentRecord(id: $0.id, payerId: userId, amount: $0.amount, method: $0.method, module: .qattah, groupId: id,
                                 status: .succeeded, createdAt: $0.answeredAt ?? $0.sentAt, recordedBy: hostId) }
    }

    /// The part of what they've paid that no receipt explains: marked as paid, but its receipt was
    /// never saved (31 Dec, Sarah).
    func paidWithoutReceipt(_ userId: String, receipts: [PaymentRecord]) -> Money {
        let known = receipts.reduce(Money.zero) { $0 + $1.amount }
        let total = paid[userId] ?? .zero
        return total > known ? total - known : .zero
    }

    /// "Mark as paid" has no payment to check, only the cash receipt the host saved with it.
    func isMarkedByHost(_ receipt: PaymentRecord) -> Bool {
        receipt.module == .qattah && receipt.groupId == id && receipt.recordedBy == hostId
            && receipt.payerId != hostId && payments?[receipt.id] == nil
    }

    /// The host marked someone as paid by mistake and reported it: the admin can take it back.
    func canMarkNotPaid(_ receipt: PaymentRecord, admin: String, reporter: String?) -> Bool {
        isMarkedByHost(receipt) && receipt.status == .succeeded && reporter == hostId
            && ![hostId, receipt.payerId].contains(admin)
            && (paid[receipt.payerId] ?? .zero) >= receipt.amount
    }

    /// This money didn't arrive after all. A Qattah that had closed because everything was paid opens
    /// again, so they can record it. Answers about closing were given on wrong numbers, so they go too.
    mutating func takeBackPaid(_ amount: Money, from userId: String) {
        let wasSettled = isSettled
        let left = (paid[userId] ?? .zero) - amount
        paid[userId] = left > .zero ? left : nil
        closeRequestedAt = nil
        closeApprovals = []
        hiddenFor.removeAll { $0 == userId || $0 == hostId } // back on their list
        if status == .closed, wasSettled, !isSettled { status = .open }
    }
}

/// "Mark as paid" whose cash receipt isn't saved yet. Kept on the host's phone, so closing the app
/// before Undo is over doesn't lose the receipt (31 Dec, Sarah).
struct UnsavedCash: Codable, Equatable, Sendable {
    /// Also the receipt's id, so saving it twice can't make two.
    let id: String
    let hostId: String
    let qattahId: String
    let userId: String
    let amount: Money

    var receipt: PaymentRecord {
        PaymentRecord(id: id, payerId: userId, amount: amount, method: .cash, module: .qattah, groupId: qattahId,
                      status: .succeeded, recordedBy: hostId)
    }

    /// Those this run of the app is already taking care of.
    @MainActor static var waiting: Set<String> = []

    private static func key(_ hostId: String) -> String { "unsavedCash.\(hostId)" }

    static func all(hostId: String, defaults: UserDefaults = .standard) -> [UnsavedCash] {
        defaults.data(forKey: key(hostId)).flatMap { try? JSONDecoder().decode([UnsavedCash].self, from: $0) } ?? []
    }

    @MainActor static func keep(_ cash: UnsavedCash, defaults: UserDefaults = .standard) {
        waiting.insert(cash.id)
        save(all(hostId: cash.hostId, defaults: defaults).filter { $0.id != cash.id } + [cash], hostId: cash.hostId, defaults)
    }

    @MainActor static func forget(_ cash: UnsavedCash, defaults: UserDefaults = .standard) {
        waiting.remove(cash.id)
        save(all(hostId: cash.hostId, defaults: defaults).filter { $0.id != cash.id }, hostId: cash.hostId, defaults)
    }

    private static func save(_ list: [UnsavedCash], hostId: String, _ defaults: UserDefaults) {
        defaults.set(list.isEmpty ? nil : try? JSONEncoder().encode(list), forKey: key(hostId))
    }
}
