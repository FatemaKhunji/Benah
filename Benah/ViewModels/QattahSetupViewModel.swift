// QattahSetupViewModel.swift
// Tasks Q2–Q5 (Ghufran Shehab): creating a Qattah.
//   • Q2 equal split:          total ÷ people
//   • Q3 custom split:         an amount per person that must add up to the total
//   • Q4 target collection:    collect towards a goal
//   • Q5 flexible collection:  no target, people give what they want
//   • R1–R4 scanned receipt:   scan, fix the lines, send; everyone ticks their items
//
// The host is always included. Members are picked with the shared PeoplePicker (the
// phone's contacts that are on Benah), the same one Jam'iya uses.

import Foundation
import Observation

@Observable
@MainActor
final class QattahSetupViewModel {
    let kind: Qattah.Kind

    var title = ""
    /// The bill total (equal / custom) or the target (target collection).
    var amountText = ""
    /// userIds of the people chosen, not counting the host.
    var selectedIds: Set<String> = []
    /// Custom split only: userId → amount typed for that person.
    var customTexts: [String: String] = [:]

    /// Receipt only: one line being edited (name, quantity and the price of one).
    struct DraftItem: Identifiable, Hashable {
        /// The line as the receipt printed it. Its total is used until the host changes the
        /// quantity or price, because 3 for 1.000 isn't exactly 3 × 0.333.
        struct Printed: Hashable {
            let quantity: Int
            let priceText: String
            let total: Money
        }

        let id: String
        var name = ""
        var quantity = 1
        var priceText = ""
        var printed: Printed?
        /// The person the host says had it. nil: everyone picks for themselves.
        var assignee: String?

        /// The price of one.
        var price: Money? { Money(text: priceText) }
        var lineTotal: Money? {
            if let printed, printed.quantity == quantity, printed.priceText == priceText { return printed.total }
            return price.map { $0 * quantity }
        }
    }
    /// Receipt only: the lines read from the photo (or typed), editable.
    var items: [DraftItem] = []
    /// Receipt only: VAT, service and discount as typed.
    var vatText = ""
    var serviceText = ""
    var discountText = ""
    /// Receipt only: the item prices already include the VAT, so it isn't added again.
    var vatIncluded = false { didSet { vatNeedsCheck = false } }
    /// The scan couldn't tell if VAT is in the prices: the host is asked to check.
    private(set) var vatNeedsCheck = false
    /// Receipt only: the TOTAL printed on the receipt, to compare with the lines.
    private(set) var scannedTotal: Money?

    /// userId → full name of the people picked (read one profile at a time: the rules
    /// don't allow listing every user).
    private(set) var names: [String: String] = [:]
    private(set) var isSaving = false
    var errorMessage: String?

    private let session: AppSession

    init(kind: Qattah.Kind, session: AppSession) {
        self.kind = kind
        self.session = session
    }

    // MARK: - What the screen shows

    var hostId: String { session.userId ?? "" }

    var needsAmount: Bool { kind != .flexible && kind != .itemised }

    var amountLabel: String { kind == .target ? "Target amount" : "Bill total" }

    var amount: Money? { Money(text: amountText) }

    /// Host first, then the chosen people A–Z.
    var participantIds: [String] {
        let others = selectedIds.sorted {
            name(for: $0).localizedCaseInsensitiveCompare(name(for: $1)) == .orderedAscending
        }
        return [hostId] + others
    }

    func name(for userId: String) -> String {
        if userId == hostId { return "You" }
        return names[userId] ?? "Member"
    }

    /// Equal split: each person's share. The first people pay the leftover fils.
    var equalShares: [String: Money] {
        guard let amount, participantIds.count > 1 else { return [:] }
        let parts = amount.split(into: participantIds.count)
        return Dictionary(uniqueKeysWithValues: zip(participantIds, parts))
    }

    /// Custom split: what has been typed for each person (blank counts as zero).
    var customShares: [String: Money] {
        var shares: [String: Money] = [:]
        for id in participantIds {
            shares[id] = Money(text: customTexts[id] ?? "") ?? .zero
        }
        return shares
    }

    var allocated: Money { customShares.values.reduce(.zero, +) }

    var remaining: Money { (amount ?? .zero) - allocated }

    /// Ids whose typed amount can't be read as money.
    private var invalidCustomIds: [String] {
        participantIds.filter { id in
            let text = customTexts[id] ?? ""
            return !text.trimmingCharacters(in: .whitespaces).isEmpty && Money(text: text) == nil
        }
    }

    // MARK: - Receipt

    var vat: Money { Money(text: vatText) ?? .zero }
    var discount: Money { Money(text: discountText) ?? .zero }

    /// What is added on top of the items: service, and VAT when it isn't in the prices.
    var extras: Money { (Money(text: serviceText) ?? .zero) + (vatIncluded ? .zero : vat) }

    private var itemsTotal: Money { items.compactMap(\.lineTotal).reduce(.zero, +) }

    /// Items plus extras minus the discount: what the Qattah will collect.
    var receiptTotal: Money { max(.zero, itemsTotal + extras - discount) }

    /// The receipt says a different total than the lines add up to (a line was misread).
    /// A few fils are only the shop's rounding.
    var totalMismatch: Money? {
        guard let scannedTotal, abs(scannedTotal.fils - receiptTotal.fils) > 5 else { return nil }
        return scannedTotal
    }

    /// Fills the lines from the text read on the photo (replaces what was there).
    func applyScan(rows: [String]) {
        let parsed = ReceiptParser.parse(rows)
        items = parsed.items.map {
            let priceText = $0.unitPrice.plainText
            return DraftItem(id: session.store.newId(), name: $0.name, quantity: $0.quantity, priceText: priceText,
                             printed: .init(quantity: $0.quantity, priceText: priceText, total: $0.total))
        }
        func text(_ money: Money) -> String { money > .zero ? money.plainText : "" }
        vatText = text(parsed.vat)
        serviceText = text(parsed.service)
        discountText = text(parsed.discount)
        vatIncluded = parsed.vatIncluded
        vatNeedsCheck = parsed.vatUncertain
        scannedTotal = parsed.total
    }

    /// A new empty line, for the edit sheet. It's only added when saved.
    func newItem() -> DraftItem { DraftItem(id: session.store.newId()) }

    /// Puts an edited line back (or adds a new one).
    func save(_ item: DraftItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
    }

    /// The person assigned to a line, if they're still in the Qattah.
    func assignee(of item: DraftItem) -> String? {
        item.assignee.flatMap { participantIds.contains($0) ? $0 : nil }
    }

    func assign(_ itemId: String, to userId: String?) {
        guard let index = items.firstIndex(where: { $0.id == itemId }) else { return }
        items[index].assignee = userId
    }

    /// Lines nobody is assigned to yet (everyone picks those).
    var unassignedCount: Int { items.filter { assignee(of: $0) == nil }.count }

    /// Each person's share of the lines assigned to them, with their part of VAT, service
    /// and discount.
    var assignedAmounts: [String: Money] {
        // Huge typed prices would overflow the share maths.
        guard receiptTotal <= Qattah.maximum else { return [:] }
        let draft = draftQattah(id: "draft")
        return Dictionary(uniqueKeysWithValues: participantIds.map { ($0, draft.estimate(for: $0)) })
    }

    /// The receipt as it would be saved.
    private func draftQattah(id: String) -> Qattah {
        var qattah = Qattah(id: id, title: title.trimmingCharacters(in: .whitespaces), kind: .itemised,
                            hostId: hostId, participantIds: participantIds)
        qattah.items = items.map {
            ReceiptItem(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespaces),
                        unitPrice: $0.price ?? .zero, quantity: $0.quantity, total: $0.lineTotal)
        }
        for item in items {
            if let person = assignee(of: item) { qattah.claims[person, default: []].append(item.id) }
        }
        qattah.extras = extras
        qattah.discount = discount
        qattah.includedVat = vatIncluded ? vat : .zero
        qattah.total = receiptTotal
        return qattah
    }

    func removeItems(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
    }

    /// Why "Create" is disabled, in words. nil when everything is ready.
    var validationMessage: String? {
        if title.trimmingCharacters(in: .whitespaces).isEmpty { return "Give it a name." }
        if kind == .itemised {
            if items.isEmpty { return "Scan the receipt." }
            if items.contains(where: { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }) {
                return "Give every item a name."
            }
            if items.contains(where: { ($0.price ?? .zero) <= .zero }) {
                return "Check the prices: use numbers like 1.500."
            }
            if [vatText, serviceText, discountText].contains(where: { !$0.isEmpty && Money(text: $0) == nil }) {
                return "Check the VAT, service and discount amounts."
            }
            if discount >= itemsTotal + extras { return "The discount can't be more than the bill." }
            if receiptTotal > Qattah.maximum { return Self.tooBig }
        }
        if needsAmount {
            guard let amount, amount > .zero else { return "Enter the \(amountLabel.lowercased())." }
            if amount > Qattah.maximum { return Self.tooBig }
        }
        if selectedIds.isEmpty { return "Choose at least one person." }
        if kind == .custom {
            if !invalidCustomIds.isEmpty { return "Check the amounts: use numbers like 12.500." }
            if remaining > .zero { return "Amounts must add up to the total: \(remaining.formatted()) left." }
            if remaining < .zero { return "Amounts are \(Money(fils: -remaining.fils).formatted()) over the total." }
        }
        return nil
    }

    /// Shown in red above the button when the amount is over the limit.
    var overLimitMessage: String? {
        let total = kind == .itemised ? receiptTotal : (amount ?? .zero)
        return total > Qattah.maximum ? Self.tooBig : nil
    }

    private static let tooBig = "The most a Qattah can be is \(Qattah.maximum.formatted())."

    var canCreate: Bool { validationMessage == nil && !isSaving }

    // MARK: - Actions

    /// Reads the name of each person picked (once), so the amounts list can show it.
    func loadNames() async {
        for id in selectedIds where names[id] == nil {
            if let user = try? await session.store.get(AppUser.self, at: FirestorePath.user(id)) {
                names[id] = user.fullName
            }
        }
    }

    /// Adds a person found by their number (their name is known already).
    func add(_ user: AppUser) {
        names[user.id] = user.fullName
        selectedIds.insert(user.id)
    }

    func remove(_ userId: String) {
        selectedIds.remove(userId)
    }

    func toggle(_ userId: String) {
        let id = userId
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    /// Custom split: fill every amount with the equal share, as a starting point.
    func startWithEqualShares() {
        guard let amount, !participantIds.isEmpty else { return }
        let parts = amount.split(into: participantIds.count)
        for (id, part) in zip(participantIds, parts) {
            customTexts[id] = part.plainText
        }
    }

    /// Saves the new Qattah and tells the members. Returns true when it worked.
    func create() async -> Bool {
        guard canCreate, let uid = session.userId else { return false }
        isSaving = true
        defer { isSaving = false }

        let name = title.trimmingCharacters(in: .whitespaces)
        var qattah = Qattah(id: session.store.newId(), title: name, kind: kind,
                            hostId: uid, participantIds: participantIds)
        switch kind {
        case .equal:
            qattah.total = amount ?? .zero
            qattah.shares = equalShares
        case .custom:
            qattah.total = amount ?? .zero
            qattah.shares = customShares
        case .target:
            qattah.target = amount
        case .itemised:
            // No shares yet: everyone ticks their items, then the host finalises.
            qattah = draftQattah(id: qattah.id)
        case .flexible:
            break
        }
        // The host's own share counts as paid: they paid the bill.
        if let hostShare = qattah.shares[uid] {
            qattah.paid[uid] = hostShare
        }

        do {
            try await session.store.create(qattah, at: "\(FirestorePath.qattahs)/\(qattah.id)")
            let hostName = session.currentUser?.fullName ?? "Someone"
            let body: String = switch kind {
            case .equal, .custom: "Your share is ready to pay."
            case .target: "Help reach \((amount ?? .zero).formatted())."
            case .itemised: "Check your items and tick any others you had."
            default: "Give any amount you like."
            }
            try? await session.notifications.send(
                to: Array(selectedIds), kind: .paymentDue, module: .qattah,
                title: "\(hostName) added you to \(name)", body: body, groupId: qattah.id)
            session.analytics.log(.groupCreated, ["module": "qattah", "kind": kind.rawValue])
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
