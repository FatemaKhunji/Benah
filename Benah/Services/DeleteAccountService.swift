// DeleteAccountService.swift
// Delete account (members only): checks nothing is still running, then removes the login
// and the profile. The name then shows as "Deleted member" in groups that are finished.
//
// Steps of `delete(password:)`:
//   1. sign in again with the password (a fresh sign-in, which Firebase needs for this)
//   2. check again that nothing is running
//   3. leave every Jam'iya that hasn't started, so the place and the turn are free again
//      and the host can add someone else (it can't start without them)
//   4. remove this person's notifications, saved lists and device, their number lookups
//      and their profile
//   5. remove the login, then sign out of the app
// Payment receipts stay: they are the records of the people who were paid.
//
// 📘 Learning note: order matters
// The login is removed LAST. Once it is gone the rules no longer know who is asking,
// so nothing else could be deleted after it.

import Foundation
import FirebaseAuth

/// One thing that stops the account from being deleted.
struct DeleteBlocker: Identifiable, Hashable {
    let text: String
    /// The group to open to sort it out; nil when there is nothing to open (a restriction).
    var module: Module?
    var groupId: String?
    var id: String { "\(module?.rawValue ?? "")-\(groupId ?? text)" }
}

@MainActor
struct DeleteAccountService {
    let session: AppSession

    private var store: DataStore { session.store }

    /// What stops the account from being deleted now, in plain words. Empty = it can go.
    func blockers() async throws -> [DeleteBlocker] {
        guard let uid = session.userId else { throw DataStoreError.notFound }
        var reasons: [DeleteBlocker] = []

        // 29 Dec (Sarah, agreed with Ghufran): not while restricted, and not while Benah's
        // team is looking at a report about this account. The member never learns who reported.
        if let user = session.currentUser, user.isLimited {
            let until = user.restrictedUntil.map { " until \($0.formatted(.dateTime.weekday(.wide).day().month(.wide)))" } ?? ""
            reasons.append(DeleteBlocker(text: "Your account is restricted\(until). You can delete it once the restriction ends."))
        }
        // Not try?: if it can't be checked, the account isn't deleted.
        let holds = try await store.list(ReportHold.self, in: FirestorePath.reportHolds,
                                         whereField: "userId", equals: uid)
        if !holds.isEmpty {
            reasons.append(DeleteBlocker(text: "Benah's team is looking at something about your account. You can delete it once that's done."))
        }

        let jamiyas = try await store.list(Jamiya.self, in: FirestorePath.jamiyas, whereArray: "memberIds", contains: uid)
        reasons += Self.jamiyaReasons(jamiyas, uid: uid)

        let lammahs = try await store.list(Lammah.self, in: FirestorePath.lammahs, whereArray: "participantIds", contains: uid)
        for lammah in lammahs where lammah.hostId == uid && lammah.stage != .completed {
            reasons.append(DeleteBlocker(text: "You organise the Lammah \(lammah.title).", module: .lammah, groupId: lammah.id))
        }

        let qattahs = try await store.list(Qattah.self, in: FirestorePath.qattahs, whereArray: "participantIds", contains: uid)
        for qattah in qattahs where qattah.status == .open || qattah.status == .voting {
            if qattah.hostId == uid {
                reasons.append(DeleteBlocker(text: "You host the Qattah \(qattah.title). Close it first.", module: .qattah, groupId: qattah.id))
            } else if (qattah.paid[uid] ?? .zero) > .zero || (qattah.shares[uid] ?? .zero) > .zero {
                reasons.append(DeleteBlocker(text: "You have money in the Qattah \(qattah.title), which is still open.",
                                             module: .qattah, groupId: qattah.id))
            }
        }
        return reasons
    }

    static func jamiyaReasons(_ jamiyas: [Jamiya], uid: String) -> [DeleteBlocker] {
        jamiyas.compactMap { jamiya -> DeleteBlocker? in
            guard jamiya.status != .completed, jamiya.memberIds.contains(uid) else { return nil }
            if jamiya.hostId == uid {
                return DeleteBlocker(text: "You host the Jam'iya \(jamiya.name). Finish it first.", module: .jamiya, groupId: jamiya.id)
            }
            guard jamiya.status == .active else { return nil }
            return DeleteBlocker(text: "You are in the Jam'iya \(jamiya.name), which is running.", module: .jamiya, groupId: jamiya.id)
        }
    }

    /// Takes this person out of every Jam'iya that hasn't started, like Leave does: the place and
    /// the turn are free and the host is told. Throws if one couldn't be left, or started meanwhile.
    static func leaveWaitingJamiyas(me: AppUser, store: DataStore) async throws {
        func mine() async throws -> [Jamiya] {
            try await store.list(Jamiya.self, in: FirestorePath.jamiyas, whereArray: "memberIds", contains: me.id)
                .filter { $0.memberIds.contains(me.id) }
        }
        let service = JamiyaService(store: store, me: me)
        for jamiya in try await mine() where jamiya.status == .waiting && jamiya.hostId != me.id {
            if jamiya.invited.contains(me.id) {
                try await service.declineInvitation(jamiya.id)
                continue
            }
            // Their open swap requests close too. Not a reason to stop: without them in it, nobody can accept one.
            let swaps = (try? await store.list(SwapRequest.self, in: FirestorePath.swapRequests(of: jamiya.id))) ?? []
            for request in swaps where request.fromUserId == me.id && request.status == .pending {
                try? await service.cancel(request, in: jamiya.id)
            }
            try await service.leave(jamiya.id)
        }
        // It may have started in that moment (leaving then does nothing): the account stays.
        if let reason = jamiyaReasons(try await mine(), uid: me.id).first { throw DeleteAccountError.blocked(reason.text) }
    }

    /// Deletes the account. Throws the sign-in error when the password is wrong.
    func delete(password: String) async throws {
        guard let user = session.currentUser, user.role == .member else { throw DataStoreError.notFound }
        let uid = user.id
        let digits = PhoneFormat.digits(user.phone)

        // 1. A fresh sign-in: the password must be right, and Firebase asks for a recent one.
        _ = try await session.logIn(phone: user.phone, password: password)

        // 2. Nothing may have started since the screen opened.
        let reasons = try await blockers()
        if let first = reasons.first { throw DeleteAccountError.blocked(first.text) }

        // 3. Out of the Jam'iyas that haven't started, while the login and the name still exist.
        try await Self.leaveWaitingJamiyas(me: user, store: store)

        // 4. This person's own data. A failure here stops before the login is removed.
        for note in try await store.list(AppNotification.self, in: FirestorePath.notifications(of: uid)) {
            try await store.delete(at: "\(FirestorePath.notifications(of: uid))/\(note.id)")
        }
        for group in try await store.list(SavedGroup.self, in: FirestorePath.savedGroups(of: uid)) {
            try await store.delete(at: "\(FirestorePath.savedGroups(of: uid))/\(group.id)")
        }
        for person in try await store.list(Person.self, in: FirestorePath.people(of: uid)) {
            try await store.delete(at: "\(FirestorePath.people(of: uid))/\(person.id)")
        }
        LocalNotifier.shared.stop()
        JamiyaReminders.signedOut()
        await DeviceRegistry.unregister(userId: uid, store: store)
        if digits.count == 8 {
            try? await store.delete(at: FirestorePath.phoneIndex(digits))
            try? await store.delete(at: FirestorePath.loginEmail(digits))
        }
        // Only the name and the date stay, for admins, for 30 days (29 Dec, Sarah).
        try? await store.set(DeletedAccount(id: uid, name: user.fullName), at: FirestorePath.deletedAccount(uid))
        try await store.delete(at: FirestorePath.user(uid))

        // 5. The login last, then back to the start of the app.
        BenahPIN.remove(for: uid)
        UserDefaults.standard.set(false, forKey: "appLockEnabled")
        try await session.auth.deleteCurrentUser()
        await session.signOut()
        session.signOutNotice = "Your account was deleted."
    }
}

enum DeleteAccountError: LocalizedError {
    case blocked(String)
    var errorDescription: String? {
        switch self {
        case .blocked(let reason): reason
        }
    }
}
