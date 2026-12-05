// JoinWithCodeViewModel.swift
// "Join with a code" on Home (H1, Fatima Alrafaei).
//
// A host shares a 6-character code (e.g. FAM482). The user types it, we find the
// Jam'iya or Lammah with that code, show what it is, and on "Send request":
//   1. save a JoinRequest in joinRequests/{id}   (the host approves it later)
//   2. send the host a notification through NotificationService (it shows up in
//      the host's Notifications list and on their bell straight away)
//
// Nothing here is pretend: the request and the host's notification are real
// documents in Firestore (or in the sample data store).

import Foundation
import Observation

@Observable
@MainActor
final class JoinWithCodeViewModel {
    /// What we found for the code.
    struct Match: Equatable {
        let module: Module
        let groupId: String
        let name: String
        let hostId: String
        let hostName: String
        /// e.g. "BHD 50.000 a month · 5 of 5 members"
        let detail: String
    }

    enum Step: Equatable {
        case enterCode
        case searching
        case found(Match)
        case sending(Match)
        case sent(hostName: String)
    }

    private(set) var code = ""
    private(set) var step: Step = .enterCode
    private(set) var error: String?

    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    /// Called as the user types. Codes are 6 capital letters/digits, so we tidy the text.
    func updateCode(_ text: String) {
        code = String(text.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(6))
        if step != .searching { step = .enterCode }
        error = nil
    }

    var canSearch: Bool { code.count == 6 && step == .enterCode }
    var isSearching: Bool { step == .searching }
    var isSending: Bool {
        if case .sending = step { return true }
        return false
    }

    /// The group found for the code (also while the request is being sent).
    var foundMatch: Match? {
        switch step {
        case .found(let match), .sending(let match): return match
        default: return nil
        }
    }

    // MARK: - Find the group

    func search() async {
        guard canSearch, let uid = session.userId else { return }
        step = .searching
        error = nil
        do {
            if let jamiya = try await session.store.list(Jamiya.self, in: FirestorePath.jamiyas)
                .first(where: { $0.joinCode == code }) {
                if jamiya.memberIds.contains(uid) {
                    fail("You're already in \(jamiya.name).")
                } else if jamiya.isFull {
                    fail("\(jamiya.name) is full.")
                } else if jamiya.status != .waiting {
                    fail("\(jamiya.name) has already started, so it can't take new members.")
                } else {
                    let detail = "\(jamiya.monthlyContribution.formatted()) a month · "
                        + "\(jamiya.memberIds.count) of \(jamiya.memberCount) members"
                    step = .found(await match(.jamiya, jamiya.id, jamiya.name, jamiya.hostId, detail))
                }
                return
            }
            if let lammah = try await session.store.list(Lammah.self, in: FirestorePath.lammahs)
                .first(where: { $0.joinCode == code }) {
                if lammah.participantIds.contains(uid) {
                    fail("You're already in \(lammah.title).")
                } else if lammah.stage == .completed {
                    fail("\(lammah.title) has already happened.")
                } else {
                    let detail = "\(lammah.participantIds.count) people planning"
                    step = .found(await match(.lammah, lammah.id, lammah.title, lammah.hostId, detail))
                }
                return
            }
            fail("No group has the code \(code). Check it with the person who shared it.")
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func match(_ module: Module, _ id: String, _ name: String, _ hostId: String,
                       _ detail: String) async -> Match {
        let host = try? await session.store.get(AppUser.self, at: FirestorePath.user(hostId))
        return Match(module: module, groupId: id, name: name, hostId: hostId,
                     hostName: host?.fullName ?? "the host", detail: detail)
    }

    private func fail(_ message: String) {
        error = message
        step = .enterCode
    }

    // MARK: - Send the request

    func sendRequest() async {
        guard case .found(let match) = step,
              let uid = session.userId,
              let me = session.currentUser else { return }
        step = .sending(match)
        do {
            let request = JoinRequest(id: session.store.newId(), module: match.module,
                                      groupId: match.groupId, groupName: match.name,
                                      hostId: match.hostId, requesterId: uid,
                                      requesterName: me.fullName)
            try await session.store.set(request, at: "\(FirestorePath.joinRequests)/\(request.id)")

            try await session.notifications.send(
                to: [match.hostId], kind: .joinRequest, module: match.module,
                title: "\(me.fullName) wants to join \(match.name)",
                body: "Used your join code",
                groupId: match.groupId, referenceId: request.id)

            step = .sent(hostName: match.hostName)
        } catch {
            self.error = error.localizedDescription
            step = .found(match)
        }
    }
}
