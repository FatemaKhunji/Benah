// QattahPeople.swift
// Who is in a Qattah:
//   • Collections (target, flexible) are voluntary, so people are invited: they accept or
//     decline first, like in Lammah and Jam'iya. Splits add people straight away, because
//     they already owe a share.
//   • Until someone other than the host has paid, the host can still add or remove people.

import Foundation

extension Qattah {
    /// The most people in one Qattah, host included (the rules check it too).
    static let maximumPeople = 50

    // MARK: Invitations

    /// Invited and still has to answer (only while it's open).
    func isInvited(_ userId: String) -> Bool { status == .open && invitedIds.contains(userId) }

    /// Everyone who is really in it: the host, and those who accepted.
    var joinedIds: [String] { participantIds.filter { !invitedIds.contains($0) } }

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

    // MARK: Adding and removing people

    enum PeopleError: LocalizedError, Equatable {
        case someonePaid, notPossible, tooFew, tooMany, notBalanced
        var errorDescription: String? {
            switch self {
            case .someonePaid: "Someone has paid, so the people can't change any more."
            case .notPossible: "The people of this Qattah can't be changed."
            case .tooFew: "Keep at least one other person."
            case .tooMany: "A Qattah can have \(Qattah.maximumPeople) people at most."
            case .notBalanced: "The amounts must add up to the total."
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
    mutating func setPeople(_ others: [String], customShares: [String: Money]? = nil) throws {
        guard !someonePaid else { throw PeopleError.someonePaid }
        guard canEditPeople else { throw PeopleError.notPossible }
        // Those who stay keep their place, new ones come after them.
        let wanted = Set(others).subtracting([hostId])
        let kept = participantIds.filter { wanted.contains($0) }
        let added = others.filter { wanted.contains($0) && !kept.contains($0) }
        guard !wanted.isEmpty else { throw PeopleError.tooFew }
        let people = [hostId] + kept + added
        guard people.count <= Self.maximumPeople else { throw PeopleError.tooMany }

        switch kind {
        case .equal:
            shares = Dictionary(uniqueKeysWithValues: zip(people, total.split(into: people.count)))
        case .custom:
            let amounts = customShares ?? [:]
            guard Set(amounts.keys) == Set(people), amounts.values.allSatisfy({ $0 >= .zero }),
                  amounts.values.reduce(.zero, +) == total else { throw PeopleError.notBalanced }
            shares = amounts
        case .target, .flexible:
            invitedIds = invitedIds.filter { wanted.contains($0) } + added
        case .itemised:
            break // everyone chooses their own items
        }
        // The host's own share counts as paid: they paid the bill.
        if kind == .equal || kind == .custom, paid[hostId] != nil { paid[hostId] = shares[hostId] }
        participantIds = people
    }
}
