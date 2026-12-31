// QattahPeople.swift
// Who is in a Qattah:
//   • Collections (target, flexible) are voluntary, so people are invited: they accept or
//     decline first, like in Lammah and Jam'iya. Splits add people straight away, because
//     they already owe a share.
//   • Until someone other than the host has paid, the host can still add or remove people.
//   • Someone in a collection can leave it. What they gave stays.

import Foundation

extension Qattah {
    /// The most people in one Qattah, host included (the rules check it too).
    static let maximumPeople = 50

    // MARK: Invitations

    /// Invited and still has to answer (only while it's open).
    func isInvited(_ userId: String) -> Bool { status == .open && invitedIds.contains(userId) }

    /// Everyone in it now: those who left are only kept for the records.
    var currentIds: [String] { participantIds.filter { !leftIds.contains($0) } }

    /// Everyone who is really in it: the host, and those who accepted.
    var joinedIds: [String] { currentIds.filter { !invitedIds.contains($0) } }

    enum InvitationError: LocalizedError, Equatable {
        case notInvited, closed
        var errorDescription: String? {
            switch self {
            case .notInvited: "This invitation isn't available any more."
            case .closed: "This collection has ended."
            }
        }
    }

    mutating func acceptInvitation(_ userId: String) throws {
        guard status == .open else { throw InvitationError.closed }
        guard invitedIds.contains(userId) else { throw InvitationError.notInvited }
        invitedIds.removeAll { $0 == userId }
    }

    mutating func declineInvitation(_ userId: String) throws {
        guard invitedIds.contains(userId) else { throw InvitationError.notInvited }
        invitedIds.removeAll { $0 == userId }
        participantIds.removeAll { $0 == userId }
    }

    // MARK: Leaving a collection

    enum LeaveError: LocalizedError, Equatable {
        case notPossible, paymentWaiting, notLeft
        var errorDescription: String? {
            switch self {
            case .notPossible: "You can't leave this Qattah."
            case .paymentWaiting: "Your payment is still waiting for the host. You can leave once they answer it."
            case .notLeft: "You're already in it."
            }
        }
    }

    func hasLeft(_ userId: String) -> Bool { leftIds.contains(userId) }

    /// Splits can't be left: everyone owes a share. The host ends the collection instead.
    func canLeave(_ userId: String) -> Bool {
        isCollection && status == .open && userId != hostId && joinedIds.contains(userId)
    }

    mutating func leave(_ userId: String) throws {
        guard canLeave(userId) else { throw LeaveError.notPossible }
        guard waitingPayment(of: userId) == nil else { throw LeaveError.paymentWaiting }
        leftIds.append(userId)
    }

    /// Undo of leaving. Also when it closed meanwhile: they are back as they were.
    mutating func comeBack(_ userId: String) throws {
        guard hasLeft(userId) else { throw LeaveError.notLeft }
        leftIds.removeAll { $0 == userId }
    }

    /// Someone who left had hidden their amount: then the sum of who left isn't shown either.
    var hidesGivenByLeft: Bool { leftIds.contains { hidesAmount($0) && (paid[$0] ?? .zero) > .zero } }

    /// What people who left had given. It still counts.
    var givenByLeft: Money { leftIds.compactMap { paid[$0] }.reduce(.zero, +) }

    // MARK: Hiding my amount

    func hidesAmount(_ userId: String) -> Bool { hiddenAmountIds.contains(userId) }

    mutating func setHidesAmount(_ hides: Bool, for userId: String) {
        hiddenAmountIds.removeAll { $0 == userId }
        if hides { hiddenAmountIds.append(userId) }
    }

    /// Splits: everyone sees every share. Collections are voluntary: my own amount, and the
    /// host sees the others', except hidden ones. (Checking a payment always shows its amount.)
    func showsAmount(of userId: String, to viewer: String) -> Bool {
        guard isCollection, userId != viewer else { return true }
        return viewer == hostId && !hidesAmount(userId)
    }

    // MARK: Adding and removing people

    enum PeopleError: LocalizedError, Equatable {
        case someonePaid, notPossible, tooFew, tooMany, notBalanced, paymentWaiting, paymentToCheck, changedSince
        var errorDescription: String? {
            switch self {
            case .someonePaid: "Someone has paid, so the people can't change any more."
            case .notPossible: "The people of this Qattah can't be changed."
            case .tooFew: "Keep at least one other person."
            case .tooMany: "A Qattah can have \(Qattah.maximumPeople) people at most."
            case .notBalanced: "The amounts must add up to the total."
            case .paymentWaiting: "Answer their payment first, then you can remove them."
            case .paymentToCheck: "A payment is waiting for you to check. Answer it before you change what people owe."
            case .changedSince: "It changed since, so this can't be undone. Use Edit people instead."
            }
        }
    }

    /// Someone other than the host paid (or was marked as paid).
    var someonePaid: Bool { paid.keys.contains { $0 != hostId } }

    /// The host can still add or remove people. (A Lammah's costs follow the Lammah.)
    var canEditPeople: Bool {
        status == .open && !isFinished && !someonePaid && linkedLammahId == nil
            && (kind != .itemised || isPicking)
    }

    /// Changes who is in it. An equal split is divided again; a custom split needs
    /// everyone's new amount; people added to a collection are invited first.
    /// `known`: who the host saw in it. Someone who joined with the code since then stays.
    mutating func setPeople(_ others: [String], customShares: [String: Money]? = nil, known: [String]? = nil) throws {
        guard !someonePaid else { throw PeopleError.someonePaid }
        guard canEditPeople else { throw PeopleError.notPossible }
        // Those who stay keep their place, new ones come after them.
        // Those who left stay too, for the records.
        let justJoined = known.map { seen in currentIds.filter { !seen.contains($0) } } ?? []
        let wanted = Set(others + justJoined).subtracting([hostId])
        let kept = participantIds.filter { $0 != hostId && (wanted.contains($0) || hasLeft($0)) }
        let added = others.filter { wanted.contains($0) && !kept.contains($0) }
        guard !wanted.isEmpty else { throw PeopleError.tooFew }
        guard currentIds.allSatisfy({ $0 == hostId || wanted.contains($0) || waitingPayment(of: $0) == nil })
        else { throw PeopleError.paymentWaiting }
        let people = [hostId] + kept + added
        guard people.count <= Self.maximumPeople else { throw PeopleError.tooMany }

        switch kind {
        case .equal:
            let equal = Dictionary(uniqueKeysWithValues: zip(people, total.split(into: people.count)))
            guard waitingPaymentsFit(equal) else { throw PeopleError.paymentToCheck }
            shares = equal
        case .custom:
            let amounts = customShares ?? [:]
            guard Set(amounts.keys) == Set(people), amounts.values.allSatisfy({ $0 >= .zero }),
                  amounts.values.reduce(.zero, +) == total else { throw PeopleError.notBalanced }
            guard waitingPaymentsFit(amounts) else { throw PeopleError.paymentToCheck }
            shares = amounts
        case .target, .flexible:
            // Someone who left and is added again gets a new invitation.
            let returning = leftIds.filter { wanted.contains($0) }
            leftIds.removeAll { returning.contains($0) }
            invitedIds = invitedIds.filter { wanted.contains($0) } + returning + added
        case .itemised:
            // Everyone chooses their own items. What someone removed had chosen is free again.
            picks = picks.filter { people.contains($0.key) }
            shares = shares.filter { people.contains($0.key) }
        }
        // The host's own share counts as paid: they paid the bill.
        if kind == .equal || kind == .custom, paid[hostId] != nil { paid[hostId] = shares[hostId] }
        participantIds = people
    }

    /// With these shares, can the host still confirm every payment that waits? (A payment can't
    /// be more than what its sender owes.)
    private func waitingPaymentsFit(_ shares: [String: Money]) -> Bool {
        waitingPayments.allSatisfy { payment in
            guard let share = shares[payment.payerId] else { return true }
            return (paid[payment.payerId] ?? .zero) + payment.amount <= share
        }
    }

    /// Whether removing this person can be undone. Someone who had accepted a collection must
    /// accept again, and items someone had chosen on a receipt are free for the others, so
    /// putting them back wouldn't restore what was.
    func canUndoRemoving(_ userIds: [String]) -> Bool {
        isCollection ? userIds.allSatisfy(invitedIds.contains) : userIds.allSatisfy { picks[$0] == nil }
    }

    /// Undo of `setPeople`: exactly as it was `before`, if nothing changed since it became `after`.
    mutating func undoPeople(_ before: Qattah, _ after: Qattah) throws {
        guard canEditPeople, participantIds == after.participantIds, invitedIds == after.invitedIds,
              leftIds == after.leftIds, shares == after.shares, picks == after.picks else { throw PeopleError.changedSince }
        guard waitingPaymentsFit(before.shares) else { throw PeopleError.paymentToCheck }
        participantIds = before.participantIds
        invitedIds = before.invitedIds
        shares = before.shares
        paid[hostId] = before.paid[hostId]
    }
}
