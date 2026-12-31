// QattahSetupViewModel.swift
// Tasks Q2–Q5 (Ghufran Shehab): creating a Qattah.
//   • Q2 equal split:          total ÷ people
//   • Q3 custom split:         an amount per person that must add up to the total
//   • Q4 target collection:    collect towards a goal
//   • Q5 flexible collection:  no target, people give what they want
//   • R1–R4 scanned receipt:   part of the two splits. A scan fills the bill total. In a
//                              custom split everyone then chooses (and pays for) their items
//
// The host is always included. Members are picked with the shared PeoplePicker (the
// phone's contacts that are on Benah), the same one Jam'iya uses.

import Foundation
import Observation

@Observable
@MainActor
final class QattahSetupViewModel {
    /// The type picked in "New Qattah".
    let kind: Qattah.Kind
    /// Custom split with a scanned receipt: everyone chooses the items they had. The type
    /// picked decides it (an equal split only takes the total), so there is no switch.
    private(set) var byItems = false
    /// What is saved: a split by items is stored as `itemised`.
    var savedKind: Qattah.Kind { byItems ? .itemised : kind }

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

    /// "Edit people" of a Qattah that is already sent: the same people and amounts.
    init(editing qattah: Qattah, session: AppSession) {
        kind = qattah.kind
        self.session = session
        title = qattah.title
        amountText = qattah.total.plainText
        selectedIds = Set(qattah.currentIds.filter { $0 != qattah.hostId })
        customTexts = qattah.shares.mapValues(\.plainText)
        showErrors = true // it's filled in already
    }

    // MARK: - What the screen shows

    var hostId: String { session.userId ?? "" }

    /// Splitting a bill (it can be scanned), not collecting money.
    var isSplit: Bool { kind == .equal || kind == .custom }

    /// The amount is typed. (By items, it's what the receipt adds up to.)
    var needsAmount: Bool { kind != .flexible && !byItems }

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
    var receiptTotal: Money { max(.zero, itemsTotal + extras - discount + rounding) }

    /// Shops and delivery apps round what you pay: the lines make 9.558, the receipt says 9.550.
    var rounding: Money {
        guard let scannedTotal else { return .zero }
        let difference = scannedTotal - (itemsTotal + extras - discount)
        return abs(difference.fils) <= ReceiptParser.roundedBy ? difference : .zero
    }

    /// Something was read, but no total to compare the lines with.
    private(set) var totalNotFound = false

    /// The receipt says a different total than the lines add up to (a line was misread).
    /// A few fils are only the shop's rounding.
    var totalMismatch: Money? {
        guard let scannedTotal, abs(scannedTotal.fils - receiptTotal.fils) > 5 else { return nil }
        return scannedTotal
    }

    /// Splitting the total of a scanned bill, but the typed total isn't what the items add
    /// up to: one of the two was misread.
    var amountMismatch: Money? {
        guard !byItems, !items.isEmpty, let amount, abs(amount.fils - receiptTotal.fils) > 5 else { return nil }
        return receiptTotal
    }

    /// After a scan that didn't go well: how to take a better photo.
    private(set) var photoTip: ReceiptPhotoTip?
    /// Tips in a row. After the first one the screen offers typing instead.
    private(set) var photoTipCount = 0

    func dismissPhotoTip() { photoTip = nil }

    /// Fills the lines and the bill total from the text read on the photo (replaces what
    /// was there). Changes nothing but the tip when no price was found.
    func applyScan(rows: [String], light: ReceiptPhotoTip? = nil) {
        let parsed = ReceiptParser.parse(rows)
        photoTip = ReceiptPhotoTip.tip(for: parsed, light: light)
        photoTipCount = photoTip == nil ? 0 : photoTipCount + 1
        guard !parsed.items.isEmpty || (parsed.total ?? .zero) > .zero else { return }
        items = parsed.items.map {
            let priceText = $0.unitPrice.plainText
            return DraftItem(id: session.store.newId(), name: String($0.name.prefix(Self.longestItemName)), quantity: $0.quantity, priceText: priceText,
                             printed: .init(quantity: $0.quantity, priceText: priceText, total: $0.total))
        }
        func text(_ money: Money) -> String { money > .zero ? money.plainText : "" }
        vatText = text(parsed.vat)
        serviceText = text(parsed.service)
        discountText = text(parsed.discount)
        vatIncluded = parsed.vatIncluded
        vatNeedsCheck = parsed.vatUncertain
        scannedTotal = parsed.total
        totalNotFound = parsed.total == nil
        amountText = (parsed.total ?? receiptTotal).plainText
        // An equal split stays equal. Different amounts: everyone picks what they had.
        byItems = kind == .custom && !items.isEmpty
    }

    /// Everything a scan filled in, so removing it can be undone.
    struct Receipt {
        fileprivate let amountText: String, byItems: Bool, items: [DraftItem]
        fileprivate let vatText: String, serviceText: String, discountText: String
        fileprivate let vatIncluded: Bool, vatNeedsCheck: Bool, scannedTotal: Money?, totalNotFound: Bool
    }

    /// Puts a removed receipt back, unless another one was scanned or typed since.
    func putBack(_ receipt: Receipt) -> Bool {
        guard items.isEmpty, amountText.isEmpty else { return false }
        amountText = receipt.amountText
        byItems = receipt.byItems
        items = receipt.items
        (vatText, serviceText, discountText) = (receipt.vatText, receipt.serviceText, receipt.discountText)
        vatIncluded = receipt.vatIncluded
        vatNeedsCheck = receipt.vatNeedsCheck // after vatIncluded, which clears it
        scannedTotal = receipt.scannedTotal
        totalNotFound = receipt.totalNotFound
        return true
    }

    /// As if nothing was scanned: the bill total is empty again too. Returns what was there.
    @discardableResult
    func removeReceipt() -> Receipt {
        let removed = Receipt(amountText: amountText, byItems: byItems, items: items, vatText: vatText,
                              serviceText: serviceText, discountText: discountText, vatIncluded: vatIncluded,
                              vatNeedsCheck: vatNeedsCheck, scannedTotal: scannedTotal, totalNotFound: totalNotFound)
        defer { showErrors = false } // the amount is empty because of this, not a mistake
        amountText = ""
        photoTip = nil
        byItems = false
        items = []
        (vatText, serviceText, discountText) = ("", "", "")
        vatIncluded = false
        scannedTotal = nil
        totalNotFound = false
        return removed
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

    /// The receipt as it would be saved.
    private func draftQattah(id: String) -> Qattah {
        var qattah = Qattah(id: id, title: title.trimmingCharacters(in: .whitespaces), kind: .itemised,
                            hostId: hostId, participantIds: participantIds)
        qattah.items = items.map {
            ReceiptItem(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespaces),
                        unitPrice: $0.price ?? .zero, quantity: $0.quantity, total: $0.lineTotal)
        }
        // The rounding goes with them, so the saved bill is exactly the receipt's total.
        qattah.extras = extras + max(.zero, rounding)
        qattah.discount = discount + max(.zero, .zero - rounding)
        qattah.includedVat = vatIncluded ? vat : .zero
        qattah.total = receiptTotal
        return qattah
    }

    /// Returns where it was, for the undo.
    @discardableResult
    func delete(_ item: DraftItem) -> Int? {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return nil }
        items.remove(at: index)
        return index
    }

    /// Undo of `delete`. False when the receipt itself is gone meanwhile.
    func putBack(_ item: DraftItem, at index: Int) -> Bool {
        guard byItems, !items.contains(where: { $0.id == item.id }) else { return false }
        items.insert(item, at: min(index, items.count))
        return true
    }

    /// Why "Create" is disabled, in words. nil when everything is ready.
    var validationMessage: String? {
        if let problem = Self.nameProblem(title, what: "it", most: Self.longestTitle) { return problem }
        if byItems, let problem = receiptProblem { return problem }
        if needsAmount {
            guard let amount, amount > .zero else { return "Enter the \(amountLabel.lowercased())." }
            if amount > Qattah.maximum { return Self.tooBig }
        }
        return peopleProblem
    }

    static let longestTitle = 40
    static let longestItemName = 60
    static let mostItems = 200 // the rules check it too

    /// A name needs a letter or a number ("..." isn't one) and can't be too long.
    static func nameProblem(_ name: String, what: String, most: Int) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Give \(what) a name." }
        if !name.contains(where: { $0.isLetter || $0.isNumber }) { return "Use letters or numbers in the name." }
        if name.count > most { return "Keep the name under \(most + 1) characters." }
        return nil
    }

    /// What's wrong with one line of the receipt.
    static func problem(with item: DraftItem) -> String? {
        nameProblem(item.name, what: "every item", most: longestItemName) ?? priceProblem(item) ?? quantityProblem(item)
    }

    static func priceProblem(_ item: DraftItem) -> String? {
        guard let price = item.price, price > .zero else { return "Enter a price like 1.500." }
        return nil
    }

    static let quantities = 1...999
    static func quantityProblem(_ item: DraftItem) -> String? {
        if !quantities.contains(item.quantity) { return "The quantity must be from 1 to 999." }
        if (item.lineTotal ?? .zero) > Qattah.maximum { return "This line is more than \(Qattah.maximum.formatted())." }
        return nil
    }

    private var receiptProblem: String? {
        if let itemsProblem { return itemsProblem }
        if let item = items.first(where: { Self.problem(with: $0) != nil }), let problem = Self.problem(with: item) {
            return item.name.trimmingCharacters(in: .whitespaces).isEmpty ? problem : "\(item.name): \(problem)"
        }
        return vatError ?? serviceError ?? discountError ?? (receiptTotal > Qattah.maximum ? Self.tooBig : nil)
    }

    private var itemsProblem: String? {
        if items.isEmpty { return "Add at least one item." }
        if items.count > Self.mostItems { return "A receipt can have \(Self.mostItems) items at most." }
        return nil
    }

    /// What's wrong with the people or their amounts (also used by "Edit people").
    var peopleProblem: String? { whoProblem ?? sharesProblem }

    private var whoProblem: String? {
        if selectedIds.isEmpty { return "Choose at least one person." }
        if participantIds.count > Qattah.maximumPeople { return "A Qattah can have \(Qattah.maximumPeople) people at most." }
        if savedKind == .equal, let amount, amount.fils < participantIds.count {
            return "The total is too small to split between \(participantIds.count) people."
        }
        return nil
    }

    private var sharesProblem: String? {
        guard savedKind == .custom else { return nil }
        if !invalidCustomIds.isEmpty { return "Check the amounts: use numbers like 12.500." }
        if remaining > .zero { return "Amounts must add up to the total: \(remaining.formatted()) left." }
        if remaining < .zero { return "Amounts are \(Money(fils: -remaining.fils).formatted()) over the total." }
        if customShares.allSatisfy({ $0.key == hostId || $0.value == .zero }) {
            return "Give at least one other person an amount."
        }
        return nil
    }

    private static let tooBig = "The most a Qattah can be is \(Qattah.maximum.formatted())."

    // MARK: - What's shown in red, under each field

    /// Create was tapped with something missing. Before that an empty form isn't red; only
    /// something typed wrong is.
    private(set) var showErrors = false

    var titleError: String? {
        guard showErrors || !title.isEmpty else { return nil }
        return Self.nameProblem(title, what: "it", most: Self.longestTitle)
    }

    /// By items, the amount is what the lines add up to.
    var amountError: String? {
        if byItems { return receiptTotal > Qattah.maximum ? Self.tooBig : nil }
        guard needsAmount else { return nil }
        guard let amount, amount > .zero else { return showErrors ? "Enter the \(amountLabel.lowercased())." : nil }
        return amount > Qattah.maximum ? Self.tooBig : nil
    }

    var peopleError: String? { showErrors || !selectedIds.isEmpty ? whoProblem : nil }

    /// Too much is wrong straight away; too little only once Create was tapped.
    var sharesError: String? { showErrors || remaining < .zero || !invalidCustomIds.isEmpty ? sharesProblem : nil }
    func isInvalidShare(_ userId: String) -> Bool { invalidCustomIds.contains(userId) }

    var itemsError: String? { showErrors ? itemsProblem : nil }

    var vatError: String? {
        if !vatText.isEmpty && Money(text: vatText) == nil { return "Enter an amount like 1.500." }
        return vat > .zero && vat >= itemsTotal ? "The VAT can't be as much as the items." : nil
    }
    var serviceError: String? {
        !serviceText.isEmpty && Money(text: serviceText) == nil ? "Enter an amount like 1.500." : nil
    }
    var discountError: String? {
        if !discountText.isEmpty && Money(text: discountText) == nil { return "Enter an amount like 1.500." }
        return discount > .zero && discount >= itemsTotal + extras ? "The discount can't be more than the bill." : nil
    }

    /// The parts of the page, to scroll to the first one that needs fixing.
    enum Part: Hashable { case name, amount, people, amounts, items }
    var firstProblem: Part? {
        if Self.nameProblem(title, what: "it", most: Self.longestTitle) != nil { return .name }
        if needsAmount, (amount ?? .zero) <= .zero || (amount ?? .zero) > Qattah.maximum { return .amount }
        if whoProblem != nil { return .people }
        if byItems, receiptProblem != nil { return .items }
        return sharesProblem == nil ? nil : .amounts
    }

    /// Create was tapped: true when everything is right, otherwise what's wrong turns red.
    func check() -> Bool {
        showErrors = true
        return validationMessage == nil
    }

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
        var qattah = Qattah(id: session.store.newId(), title: name, kind: savedKind,
                            hostId: uid, participantIds: participantIds)
        switch savedKind {
        case .equal:
            qattah.total = amount ?? .zero
            qattah.shares = equalShares
        case .custom:
            qattah.total = amount ?? .zero
            qattah.shares = customShares
        case .target:
            qattah.target = amount
            qattah.invitedIds = Array(selectedIds)
        case .itemised:
            // No shares yet: everyone chooses what they had and pays.
            qattah = draftQattah(id: qattah.id)
        case .flexible:
            qattah.invitedIds = Array(selectedIds)
        }
        // The host's own share counts as paid: they paid the bill.
        if let hostShare = qattah.shares[uid] {
            qattah.paid[uid] = hostShare
        }

        do {
            if let me = session.currentUser {   // Manage → Emergency controls (task X5)
                try await PauseCheck.ensureAllowed(.qattah, .create, me: me, store: session.store)
            }
            let path = "\(FirestorePath.qattahs)/\(qattah.id)"
            if qattah.supportsJoinCode {
                let code = QattahInvitationService.makeJoinCode()
                qattah.joinCode = code
                // Both or neither, so a shown code always works.
                try await session.store.writeTogether([
                    BatchWrite(path: path, value: qattah),
                    QattahInvitationService.lookup(for: code, qattahId: qattah.id, hostId: uid),
                ])
            } else {
                try await session.store.create(qattah, at: path)
            }
            let hostName = session.currentUser?.fullName ?? "Someone"
            let body: String = switch savedKind {
            case .equal, .custom: "Your share is ready to pay."
            case .itemised: "Choose what you had and pay."
            case .target, .flexible: "Accept or decline. Giving is voluntary."
            }
            try? await session.notifications.send(
                to: Array(selectedIds), kind: qattah.isCollection ? .invitation : .paymentDue, module: .qattah,
                title: "\(hostName) \(qattah.isCollection ? "invited" : "added") you to \(name)", body: body, groupId: qattah.id, from: uid)
            session.analytics.log(.groupCreated, ["module": "qattah", "kind": savedKind.rawValue])
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
