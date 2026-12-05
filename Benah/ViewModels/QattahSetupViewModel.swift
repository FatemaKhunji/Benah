// QattahSetupViewModel.swift
// Tasks Q2–Q5 (Ghufran Shehab): creating a Qattah.
//   • Q2 equal split:          total ÷ people
//   • Q3 custom split:         an amount per person that must add up to the total
//   • Q4 target collection:    collect towards a goal
//   • Q5 flexible collection:  no target, people give what they want
//
// The host is always included. Members are any Benah users, found by searching
// their name or mobile number (QattahPeoplePicker).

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

    /// Everyone on Benah except the host, A–Z. Searched by QattahPeoplePicker.
    private(set) var users: [AppUser] = []
    private(set) var isLoadingPeople = true
    private(set) var isSaving = false
    var errorMessage: String?

    private let session: AppSession

    init(kind: Qattah.Kind, session: AppSession) {
        self.kind = kind
        self.session = session
    }

    // MARK: - What the screen shows

    var hostId: String { session.userId ?? "" }

    var needsAmount: Bool { kind != .flexible }

    var amountLabel: String { kind == .target ? "Target amount" : "Bill total" }

    var amount: Money? { Money(text: amountText) }

    /// Host first, then the chosen people A–Z.
    var participantIds: [String] {
        [hostId] + users.map(\.id).filter { selectedIds.contains($0) }
    }

    func name(for userId: String) -> String {
        if userId == hostId { return "You" }
        return users.first { $0.id == userId }?.fullName ?? "Member"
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

    /// Why "Create" is disabled, in words. nil when everything is ready.
    var validationMessage: String? {
        if title.trimmingCharacters(in: .whitespaces).isEmpty { return "Give it a name." }
        if needsAmount {
            guard let amount, amount > .zero else { return "Enter the \(amountLabel.lowercased())." }
        }
        if selectedIds.isEmpty { return "Choose at least one person." }
        if kind == .custom {
            if !invalidCustomIds.isEmpty { return "Check the amounts: use numbers like 12.500." }
            if remaining > .zero { return "Amounts must add up to the total: \(remaining.formatted()) left." }
            if remaining < .zero { return "Amounts are \(Money(fils: -remaining.fils).formatted()) over the total." }
        }
        return nil
    }

    var canCreate: Bool { validationMessage == nil && !isSaving }

    // MARK: - Actions

    func loadPeople() async {
        defer { isLoadingPeople = false }
        guard let uid = session.userId else { return }
        do {
            let all = try await session.store.list(AppUser.self, in: FirestorePath.users)
            users = all
                .filter { $0.id != uid }
                .sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
        } catch {
            errorMessage = error.localizedDescription
        }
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
        case .flexible, .itemised:
            break
        }
        // The host's own share counts as paid: they paid the bill.
        if let hostShare = qattah.shares[uid] {
            qattah.paid[uid] = hostShare
        }

        do {
            try await session.store.set(qattah, at: "\(FirestorePath.qattahs)/\(qattah.id)")
            let hostName = session.currentUser?.fullName ?? "Someone"
            let body: String = switch kind {
            case .equal, .custom: "Your share is ready to pay."
            case .target: "Help reach \((amount ?? .zero).formatted())."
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
