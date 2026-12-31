// QattahJoining.swift
// Joining a Qattah with a code (e.g. Q-7K2Q9), like Jam'iya and Lammah: sharing the code is the
// host's approval. Only where a new person doesn't change what the others owe: the two
// collections, and a receipt where everyone picks their items. In an equal or custom split
// everyone's share is fixed, so those have no code.

import Foundation

extension Qattah {
    /// The Firestore rules check the same thing (`supportsCode`).
    var supportsJoinCode: Bool { (isCollection || isPicking) && linkedLammahId == nil }

    /// The code to show the host: only while people can still join with it.
    var openJoinCode: String? { supportsJoinCode && status == .open && !isFinished ? joinCode : nil }

    /// What is sent to someone with the code.
    func joinMessage(_ code: String) -> String {
        "Join my Qattah \"\(title)\" on Benah: download the app, open the Qattah tab, tap + then Join with a code, and enter \(code)"
    }

    enum JoinError: LocalizedError, Equatable {
        case notSupported, closed, alreadyIn, full
        var errorDescription: String? {
            switch self {
            case .notSupported: "This Qattah can't be joined with a code. Ask the host to add you."
            case .closed: "This Qattah has closed, so nobody new can join."
            case .alreadyIn: "You're already in this Qattah."
            case .full: "This Qattah is full."
            }
        }
    }

    /// Why this person can't join with the code; nil = they can.
    func joinProblem(_ userId: String) -> JoinError? {
        if joinedIds.contains(userId) { return .alreadyIn }
        guard supportsJoinCode else { return .notSupported }
        guard status == .open, !isFinished else { return .closed }
        if !participantIds.contains(userId), participantIds.count >= Self.maximumPeople { return .full }
        return nil
    }

    /// Nothing else changes: nobody's items, shares or payments.
    mutating func joinWithCode(_ userId: String) throws {
        if let problem = joinProblem(userId) { throw problem }
        if hasLeft(userId) {
            leftIds.removeAll { $0 == userId } // back as they were, with what they gave
        } else if invitedIds.contains(userId) {
            invitedIds.removeAll { $0 == userId } // the same as accepting
        } else {
            participantIds.append(userId)
        }
    }
}
