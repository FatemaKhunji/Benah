// AdminService.swift
// Task X3 (Sarah Aljannusani): every change an administrator makes goes through here.
//
//   restrict / unrestrict an account      → users/{uid}.status (+ restrictedUntil)
//                                            + restrictions/{uid} (the private reason)
//   remove a member from a group           → the group's member list
//   close a group                          → Jam'iya finished · Lammah finished · Qattah closed
//   delete a group (super admin, fake or test) → the group document and its join code
//   decide on a reported payment           → the Jam'iya payment nobody answered
//
// Each action: the person affected (and the host, for group actions) gets a notification,
// and one line is added to adminLog (read in Manage). The security rules allow these
// writes only for accounts listed in admins/{uid}, so a member can't do them even by
// changing the app.
//
// 📘 Learning note: the edits themselves are small `static` functions (e.g. `removing`)
// so the unit tests can check them without Firebase.

import Foundation

enum AdminError: LocalizedError, Equatable {
    case isAdmin, isHost, hasPaid, owesMoney, notConfirmed
    /// Not allowed right now, with the reason the screen shows (see AdminGroup).
    case blocked(String)

    var errorDescription: String? {
        switch self {
        case .isAdmin: "Administrator accounts can't be restricted here. Change them in the Firebase console."
        case .isHost: "The host can't be removed. Close the group instead."
        case .hasPaid: "This person has already paid into the Qattah, so they can't be removed. Close it instead."
        case .owesMoney: "This person still owes money in the Qattah, so they can't be removed."
        case .blocked(let reason): reason
        case .notConfirmed: "Not confirmed, nothing was changed."
        }
    }
}

@MainActor
final class AdminService {
    private let store: DataStore
    private let notifications: NotificationService
    private let admin: AppUser

    init(store: DataStore, notifications: NotificationService, admin: AppUser) {
        self.store = store
        self.notifications = notifications
        self.admin = admin
    }

    /// Face ID before a big action. On a phone (or Simulator) without Face ID set up,
    /// the confirmation alert the screen already showed is enough.
    static func confirmWithFaceID(_ reason: String) async -> Bool {
        guard BiometricService.isAvailable else { return true }
        return await BiometricService.authenticate(reason: reason)
    }

    // MARK: - Accounts

    @discardableResult
    func restrict(_ user: AppUser, for length: RestrictionLength, note: String, now: Date = .now) async throws -> AppUser {
        guard user.role != .admin else { throw AdminError.isAdmin }
        let until = length.end(from: now)
        let cleanNote = Self.clean(note)
        let saved = try await store.update(AppUser.self, at: FirestorePath.user(user.id)) { person in
            Self.restricting(&person, until: until)
        }
        // The reason goes in its own document that only this member and admins can read.
        try await store.set(AccountRestriction(id: user.id, note: cleanNote, adminId: admin.id),
                            at: FirestorePath.restriction(user.id))
        let ends = until.map { "until \($0.formatted(.dateTime.weekday(.wide).day().month(.wide)))" } ?? "until an administrator lifts it"
        let reason = cleanNote.map { " Reason: \($0)" } ?? ""
        try? await notifications.send(to: [user.id], kind: .accountLimited, module: nil,
                                      title: "Your account is restricted",
                                      body: "You can still see and pay your current groups, but you can't create or join new ones \(ends).\(reason)",
                                      from: admin.id)
        await log(.restrict, target: .user, id: user.id, name: user.fullName,
                  note: [length.title, cleanNote].compactMap { $0 }.joined(separator: " · "))
        return saved
    }

    @discardableResult
    /// Lifts a restriction. Any appeal the member still has open is closed too ("Restriction
    /// lifted"), so it doesn't stay in Reports. `keepingAppeal` is the appeal being decided
    /// right now, which the caller resolves itself.
    func unrestrict(_ user: AppUser, keepingAppeal: String? = nil, liftNote: String? = nil,
                    now: Date = .now) async throws -> AppUser {
        let saved = try await store.update(AppUser.self, at: FirestorePath.user(user.id)) { person in
            Self.lifting(&person)
        }
        try? await store.delete(at: FirestorePath.restriction(user.id))
        let theirs = (try? await store.list(Report.self, in: FirestorePath.reports,
                                            whereField: "reporterId", equals: user.id)) ?? []
        let me = (id: admin.id, name: admin.fullName)
        for appeal in theirs where appeal.isAppeal && appeal.status == .open && appeal.id != keepingAppeal {
            _ = try? await store.update(Report.self, at: "\(FirestorePath.reports)/\(appeal.id)") { saved in
                saved.handlerId = saved.handlerId ?? me.id
                saved.handlerName = saved.handlerName ?? me.name
                Self.resolving(&saved, outcome: .noAction, person: nil, note: "Restriction lifted", at: now,
                               by: me.id, name: me.name)
            }
        }
        // After an appeal the member hears that it was accepted (29 Dec, Sarah).
        try? await notifications.send(to: [user.id], kind: .accountRestored, module: nil,
                                      title: keepingAppeal == nil ? "Your account is active again" : "Your appeal was accepted",
                                      body: keepingAppeal == nil
                                        ? "You can create and join groups again."
                                        : "A Benah administrator looked at your appeal and lifted your restriction. You can create and join groups again."
                                          + (liftNote.map { " Note from the team: \($0)" } ?? ""),
                                      from: admin.id)
        await log(.unrestrict, target: .user, id: user.id, name: user.fullName, note: nil)
        return saved
    }

    /// The public part of a restriction. The reason is saved separately (AccountRestriction),
    /// and any old reason left on the profile is removed.
    nonisolated static func restricting(_ user: inout AppUser, until: Date?) {
        user.status = .limited
        user.restrictedUntil = until
        user.restrictionNote = nil
    }

    nonisolated static func lifting(_ user: inout AppUser) {
        user.status = .active
        user.restrictedUntil = nil
        user.restrictionNote = nil
    }

    /// The private reason for a restriction (nil if none was given, or it can't be read).
    static func restrictionNote(for userId: String, store: DataStore) async -> String? {
        await restrictionRecord(for: userId, store: store)?.note
    }

    /// The private restriction record: the reason and when it started.
    static func restrictionRecord(for userId: String, store: DataStore) async -> AccountRestriction? {
        try? await store.get(AccountRestriction.self, at: FirestorePath.restriction(userId))
    }

    /// One appeal per restriction: the appeal already decided for this restriction (sent
    /// after it started and kept), if any. Then "Make an appeal" isn't offered again.
    nonisolated static func decidedAppeal(_ reports: [Report], restrictedSince: Date?) -> Report? {
        reports
            .filter { $0.isAppeal && $0.status == .resolved }
            .filter { appeal in restrictedSince.map { appeal.createdAt >= $0 } ?? true }
            .max { $0.createdAt < $1.createdAt }
    }

    // MARK: - Groups

    func removeMember(_ userId: String, name: String, from group: AdminGroup, note: String) async throws {
        guard userId != group.hostId else { throw AdminError.isHost }
        if let reason = group.removeBlockedReason { throw AdminError.blocked(reason) }
        guard group.removableIds.contains(userId) else {
            throw group.owes(userId) ? AdminError.owesMoney : AdminError.hasPaid
        }
        let reportId = try await reportToChange(group)
        var lammahNews: (title: String, body: String)?
        let cleanNote = Self.clean(note)
        let why = cleanNote.map { " Reason: \($0)" } ?? ""
        switch group.source {
        case .jamiya(let j):
            _ = try await store.update(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(j.id)") {
                $0.adminReportId = reportId
                Self.removing(userId, from: &$0)
            }
        case .lammah(let l):
            let saved = try await store.update(Lammah.self, at: "\(FirestorePath.lammahs)/\(l.id)") { lammah in
                guard lammah.hostId != userId else { throw AdminError.isHost }
                lammah.adminReportId = reportId
                Self.removing(userId, from: &lammah)
            }
            lammahNews = GroupAdminAccess.news(before: l, after: saved)
        case .qattah(let q):
            _ = try await store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(q.id)") {
                $0.adminReportId = reportId
                try Self.removing(userId, from: &$0)
            }
        }
        try? await notifications.send(to: [userId], kind: .general, module: group.module,
                                      title: "You were removed from \(group.name)",
                                      body: "A Benah administrator removed you from this \(group.module.displayName).\(why)",
                                      groupId: group.id, referenceId: Self.adminActionReference, from: admin.id)
        try? await notifications.send(to: [group.hostId], kind: .general, module: group.module,
                                      title: "\(name) was removed from \(group.name)",
                                      body: "A Benah administrator removed them.\(why)",
                                      groupId: group.id, referenceId: Self.adminActionReference, from: admin.id)
        // The date or the place may only have been waiting for them.
        if let news = lammahNews {
            try? await notifications.send(to: group.memberIds.filter { $0 != userId }, kind: .planConfirmed, module: group.module,
                                          title: news.title, body: news.body, groupId: group.id, referenceId: Self.adminActionReference, from: admin.id)
        }
        await log(.removeMember, target: .init(group.module), id: group.id, name: group.name,
                  personId: userId, personName: name, note: cleanNote)
    }

    func close(_ group: AdminGroup, note: String) async throws {
        if let reason = group.closeBlockedReason { throw AdminError.blocked(reason) }
        let reportId = try await reportToChange(group)
        let cleanNote = Self.clean(note)
        switch group.source {
        case .jamiya(let j):
            _ = try await store.update(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(j.id)") {
                $0.adminReportId = reportId
                $0.status = .completed
            }
        case .lammah(let l):
            _ = try await store.update(Lammah.self, at: "\(FirestorePath.lammahs)/\(l.id)") {
                $0.adminReportId = reportId
                $0.stage = .completed
                $0.closedByAdminAt = .now
            }
        case .qattah(let q):
            _ = try await store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(q.id)") {
                $0.adminReportId = reportId
                $0.status = .closed
            }
        }
        // A confirmed Lammah that hadn't happened yet is cancelled, so the members hear that.
        let cancelled = group.upcomingLammahDate
        try? await notifications.send(to: group.memberIds, kind: .general, module: group.module,
                                      title: cancelled == nil ? "\(group.name) was closed" : "\(group.name) was cancelled",
                                      body: (cancelled.map { "A Benah administrator cancelled this Lammah planned for \($0.formatted(.dateTime.day().month(.abbreviated))). It stays in your history." }
                                             ?? "A Benah administrator closed this \(group.module.displayName). It stays in your history.")
                                        + (cleanNote.map { " Reason: \($0)" } ?? ""),
                                      groupId: group.id, referenceId: Self.adminActionReference, from: admin.id)
        await log(.closeGroup, target: .init(group.module), id: group.id, name: group.name, note: cleanNote)
    }

    /// Only for fake or test groups: it disappears for everyone and can't be undone. Only the
    /// super admin can, with a written reason (31 Dec): it's in the action log, not told to members.
    /// `keeping`: the report it was deleted from stays open, so its admin can still warn or
    /// restrict someone.
    func delete(_ group: AdminGroup, note: String, keeping keptReportId: String? = nil) async throws {
        guard try await store.get(StaffRecord.self, at: FirestorePath.admin(admin.id))?.isSuperAdmin == true else {
            throw AdminError.blocked("Only the super admin can delete a group.")
        }
        guard let cleanNote = Self.clean(note) else { throw AdminError.blocked("Write why you're deleting it first.") }
        if let reason = group.deleteBlockedReason { throw AdminError.blocked(reason) }
        if let reportId = try await reportToChange(group) {
            // A delete carries no data, so the rules read the report from the group itself.
            switch group.source {
            case .jamiya(let j):
                _ = try await store.update(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(j.id)") { $0.adminReportId = reportId }
            case .lammah(let l):
                _ = try await store.update(Lammah.self, at: "\(FirestorePath.lammahs)/\(l.id)") { $0.adminReportId = reportId }
            case .qattah(let q):
                _ = try await store.update(Qattah.self, at: "\(FirestorePath.qattahs)/\(q.id)") { $0.adminReportId = reportId }
            }
        }
        // Told first: the notification names the group, which is gone afterwards.
        try? await notifications.send(to: group.memberIds, kind: .general, module: group.module,
                                      title: "\(group.name) was removed",
                                      body: "A Benah administrator deleted this \(group.module.displayName).",
                                      referenceId: Self.adminActionReference, from: admin.id)
        switch group.source {
        case .jamiya(let j):
            try await store.delete(at: "\(FirestorePath.jamiyas)/\(j.id)")
            try? await store.delete(at: FirestorePath.joinCode(JamiyaService.normalised(j.joinCode)))
        case .lammah(let l):
            try await store.delete(at: "\(FirestorePath.lammahs)/\(l.id)")
            try? await store.delete(at: FirestorePath.joinCode(JamiyaService.normalised(l.joinCode)))
        case .qattah(let q):
            try await store.delete(at: "\(FirestorePath.qattahs)/\(q.id)")
            if let code = q.joinCode { try? await store.delete(at: FirestorePath.joinCode(JamiyaService.normalised(code))) }
        }
        await log(.deleteGroup, target: .init(group.module), id: group.id, name: group.name, note: cleanNote)
        // Its review ends with it, so that doesn't keep a hold on a group that's gone.
        try? await store.delete(at: FirestorePath.groupReview(group.id))
        await closeReports(about: group, keeping: keptReportId)
        await updateGroupHold(group.id)
    }

    /// A group with an open report: only the admin who took that report changes it (31 Dec, Sarah).
    /// Returns the report's id, saved with the change; nil when nothing is reported.
    private func reportToChange(_ group: AdminGroup) async throws -> String? {
        let reports = try await store.list(Report.self, in: FirestorePath.reports,
                                           whereField: "groupId", equals: group.id)
        return try GroupAdminAccess.reportId(for: group, in: reports, admin: admin.id)
    }

    /// The group is gone, so its open reports can't be acted on any more: they're closed
    /// ("The group was deleted") and the people who reported them are told.
    func closeReports(about group: AdminGroup, keeping keptReportId: String? = nil, now: Date = .now) async {
        let theirs = (try? await store.list(Report.self, in: FirestorePath.reports,
                                            whereField: "groupId", equals: group.id)) ?? []
        let me = (id: admin.id, name: admin.fullName)
        for report in theirs where report.status == .open && report.id != keptReportId {
            _ = try? await editAssignment(report, taking: false) { saved in
                saved.handlerId = saved.handlerId ?? me.id
                saved.handlerName = saved.handlerName ?? me.name
                Self.resolving(&saved, outcome: .noAction, person: nil, note: Self.groupDeletedNote, at: now,
                               by: me.id, name: me.name)
            }
            await releaseHold(report.id, groupId: report.groupId)
            try? await notifications.send(to: [report.reporterId], kind: .general, module: report.module,
                                          title: "We looked at your report",
                                          body: "Thank you for telling us about \"\(report.reason)\" in \(group.name). The group was removed by a Benah administrator.",
                                          groupId: nil, referenceId: Self.adminMessageReference, from: admin.id)
        }
    }

    nonisolated static let groupDeletedNote = "The group was deleted"

    /// A report that still matters when its group is gone: it's about a person, who is
    /// still on Benah (a scammer could delete the group to get away).
    nonisolated static func mattersWithoutGroup(_ report: Report) -> Bool {
        report.aboutUserId != nil
            || [ReportReason.notPaying, ReportReason.fakeProof, ReportReason.behaviour,
                ReportReason.fakeGroup].contains(report.reason)   // a fake group's host is still on Benah
    }

    /// The host deleted the group (or it ended and was removed): an open report that isn't
    /// about a person has nothing left to act on, so it's closed by itself ("The group was
    /// deleted"). Only when Firestore really says the group is gone, never when offline.
    func closeIfGroupGone(_ report: Report, now: Date = .now) async -> Bool {
        guard report.status == .open, !report.isAppeal, !report.isAsk, !Self.mattersWithoutGroup(report),
              let id = report.groupId, let module = report.module else { return false }
        let path = switch module {
        case .jamiya: "\(FirestorePath.jamiyas)/\(id)"
        case .lammah: "\(FirestorePath.lammahs)/\(id)"
        case .qattah: "\(FirestorePath.qattahs)/\(id)"
        }
        do {
            let exists: Bool = switch module {
            case .jamiya: try await store.get(Jamiya.self, at: path) != nil
            case .lammah: try await store.get(Lammah.self, at: path) != nil
            case .qattah: try await store.get(Qattah.self, at: path) != nil
            }
            guard !exists else { return false }
        } catch {
            return false   // couldn't check (offline, or no access): leave it as it is
        }
        let me = (id: admin.id, name: admin.fullName)
        let closed = try? await editAssignment(report, taking: false) { saved in
            guard saved.status == .open else { return }
            saved.handlerId = saved.handlerId ?? me.id
            saved.handlerName = saved.handlerName ?? me.name
            Self.resolving(&saved, outcome: .noAction, person: nil, note: Self.groupDeletedNote, at: now,
                           by: me.id, name: me.name)
        }
        if closed != nil { await releaseHold(report.id, groupId: report.groupId) }
        return closed != nil
    }

    // Removing someone takes them out of the member list and everything that is theirs only
    // (their turn, votes, availability). Money they already paid stays on record.

    nonisolated static func removing(_ userId: String, from j: inout Jamiya) {
        j.memberIds.removeAll { $0 == userId }
        if let invited = j.invitedIds { j.invitedIds = invited.filter { $0 != userId } }
        j.turns[userId] = nil
        j.paidThisRound[userId] = nil
    }

    nonisolated static func removing(_ userId: String, from l: inout Lammah) {
        // The same as when the host removes them: every answer of theirs goes, and a date or a
        // vote that was only waiting for them is settled.
        l.removePerson(userId)
        l.applyDatePlan()
        l.settleDateVote()
        l.settleVenueVote()
    }

    nonisolated static func removing(_ userId: String, from q: inout Qattah) throws {
        if let paid = q.paid[userId], paid > .zero { throw AdminError.hasPaid }
        if let share = q.shares[userId], share > .zero { throw AdminError.owesMoney }
        q.participantIds.removeAll { $0 == userId }
        q.shares[userId] = nil
        q.paid[userId] = nil
        q.claims[userId] = nil
        q.votes[userId] = nil
    }

    /// Trimmed, or nil when empty.
    nonisolated static func clean(_ note: String) -> String? {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(200))
    }

    // MARK: - Reports (X2)

    /// Closes a report with one of three outcomes. Warning and Restrict need the member it's
    /// about (`person`). The reporter is told it was looked at (never what happened to whom).
    func resolve(_ report: Report, outcome: Report.Outcome, person: AppUser?, length: RestrictionLength,
                 note: String, now: Date = .now) async throws {
        let cleanNote = Self.clean(note)
        if outcome.needsPerson, person == nil { throw AdminError.blocked("Choose who the report is about.") }
        try await checkIsMine(report)

        switch outcome {
        case .noAction, .warning:
            break   // a warning is sent below, once the report is closed: trying again never sends it twice
        case .restrict:
            guard let person else { break }
            try await restrict(person, for: length, note: cleanNote ?? (person.id == report.reporterId ? "" : report.reason), now: now)
        }

        let me = (id: admin.id, name: admin.fullName)
        _ = try await editAssignment(report, taking: false) { saved in
            Self.resolving(&saved, outcome: outcome, person: person, note: cleanNote, at: now,
                           by: me.id, name: me.name)
        }
        if outcome == .warning, let person {
            // No module: it's from the Benah team, so it doesn't show the group's icon.
            try? await notifications.send(to: [person.id], kind: .general, module: nil,
                                          title: "A warning from Benah",
                                          body: Self.warningText(report: report, note: cleanNote, to: person.id),
                                          groupId: report.groupId, referenceId: Self.adminMessageReference,
                                          from: admin.id)
            await log(.warn, target: .user, id: person.id, name: person.fullName,
                      note: [report.reason, cleanNote].compactMap { $0 }.joined(separator: " · "))
        }
        await releaseHold(report.id, groupId: report.groupId)
        if report.isAppeal {
            // Lifted: "Your account is active again" was already sent by unrestrict.
            if cleanNote != "Restriction lifted" {
                try? await notifications.send(to: [report.reporterId], kind: .general, module: nil,
                                              title: "Your appeal was looked at",
                                              body: "A Benah administrator looked at your appeal and your restriction stays"
                                                + (person?.restrictedUntil.map { " until \($0.formatted(.dateTime.weekday(.wide).day().month(.wide)))" } ?? "")
                                                + ". You can still see your groups and pay what you owe."
                                                + Self.appealReason(cleanNote),
                                              groupId: nil, referenceId: Self.adminMessageReference,
                                              from: admin.id)
            }
        }
        // A report from a group sends no notification (28 Dec, Sarah): the member sees its
        // progress, and the bank + 992 advice, when they open Report a problem in that group.
        // Fewer repeated notifications, and no reason to send the same report again.
        await log(report.isAppeal ? .decideAppeal : .resolveReport, target: .report, id: report.id, name: report.reason,
                  personId: person?.id, personName: person?.fullName,
                  note: outcome == .noAction && [true, false].map(ReportReason.decision).contains(cleanNote ?? "")
                    ? cleanNote : [outcome.title, cleanNote].compactMap { $0 }.joined(separator: " · "))
    }
    
    /// Only the admin who took it acts on it (checked on the newest copy, before anything happens).
    private func checkIsMine(_ report: Report) async throws {
        let current = try await store.get(Report.self, at: "\(FirestorePath.reports)/\(report.id)")
        guard current?.status == .open else { throw AdminError.blocked("This report is already resolved.") }
        guard current?.handlerId == admin.id else {
            throw AdminError.blocked(current?.handlerId == nil
                ? "Take this report first."
                : "\(current?.handlerName ?? "Another admin") is handling this report.")
        }
    }

    // MARK: - A reported Jam'iya payment

    /// Answers a payment its receiver didn't, or changes a wrong answer (see Jamiya.canMark), from the
    /// report about it. The page then closes the report.
    /// Returns the Jam'iya as saved.
    func decide(_ report: Report, received: Bool, now: Date = .now) async throws -> Jamiya {
        guard report.module == .jamiya, let jamiyaId = report.groupId, let paymentId = report.paymentId else {
            throw AdminError.blocked("This report isn't about a payment.")
        }
        try await checkIsMine(report)
        let myId = admin.id
        let reporter = report.reporterId
        let before = Captured<JamiyaPayment.Status?>(nil)
        let jamiya = try await store.update(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(jamiyaId)") { jamiya in
            before.value = jamiya.payments?[paymentId]?.status
            try Self.deciding(paymentId, received: received, by: myId, reporter: reporter, at: now, in: &jamiya)
        }
        let undoesPaid = before.value == .confirmed
        guard let payment = jamiya.payments?[paymentId] else { return jamiya }
        let payer = await name(of: payment.payerId), receiver = await name(of: payment.receiverId)
        let (payerFirst, receiverFirst) = (Self.first(payer), Self.first(receiver))
        let place = "\(jamiya.name), round \(payment.round)"
        let event: JamiyaEvent = received ? .paymentConfirmed : .paymentNotReceived
        let link = JamiyaService.paymentReference(paymentId)
        try? await notifications.send(to: [payment.payerId], kind: received ? .paymentReceived : .paymentDue, module: .jamiya,
                                      title: undoesPaid ? "Your payment was changed to not paid"
                                        : "Benah's team decided \(receiverFirst) \(received ? "received" : "didn't receive") your payment",
                                      body: undoesPaid ? "\(receiverFirst) said it was marked by mistake. Record it once you've paid · \(place)"
                                        : received ? place : "Check it, then record it again · \(place)",
                                      groupId: jamiya.id, referenceId: link, from: myId, event: event)
        try? await notifications.send(to: [payment.receiverId], kind: .paymentReceived, module: .jamiya,
                                      title: undoesPaid ? "\(payerFirst)'s payment was changed to not paid"
                                        : "Benah's team decided you \(received ? "received" : "didn't receive") \(payerFirst)'s payment",
                                      body: place, groupId: jamiya.id, referenceId: link, from: myId, event: event)
        if received, payment.kind == .cover {
            // The same as when the receiver confirms a cover.
            try? await notifications.send(to: [payment.memberId], kind: .reminder, module: .jamiya,
                                          title: "\(payerFirst) covered your payment",
                                          body: "You now owe \(payerFirst) instead of \(receiverFirst) · \(place)",
                                          groupId: jamiya.id, referenceId: JamiyaService.moneyOwedReference, from: myId, event: .debt)
        } else if undoesPaid, payment.kind == .cover {
            // They were told they owe the payer: not any more.
            try? await notifications.send(to: [payment.memberId], kind: .reminder, module: .jamiya,
                                          title: "\(payerFirst) didn't cover your payment",
                                          body: "You owe \(receiverFirst), not \(payerFirst) · \(place)",
                                          groupId: jamiya.id, referenceId: JamiyaService.moneyOwedReference, from: myId, event: .debt)
        }
        await log(.decidePayment, target: .jamiya, id: jamiya.id, name: jamiya.name, personId: payment.payerId, personName: payer,
                  note: undoesPaid ? "Changed from paid to not paid, round \(payment.round)"
                    : "\(received ? "Received" : "Not received") by \(receiver)\(received && before.value == .rejected ? " (they had said it didn't arrive)" : ""), round \(payment.round)")
        return jamiya
    }

    // MARK: - A reported Qattah payment (31 Dec, Sarah)

    /// Like a Jam'iya payment: the admin who took the report decides from the proof, also after the
    /// host answered wrongly (see Qattah.canMark). "Received" counts it as paid and saves its receipt.
    /// "Not received" on one the host confirmed, or marked as paid, takes that back.
    func decideQattah(_ report: Report, received: Bool, now: Date = .now) async throws -> Qattah {
        guard report.module == .qattah, let qattahId = report.groupId, let paymentId = report.paymentId else {
            throw AdminError.blocked("This report isn't about a payment.")
        }
        try await checkIsMine(report)
        let myId = admin.id, reporter = report.reporterId
        let path = "\(FirestorePath.qattahs)/\(qattahId)"
        let receiptPath = "\(FirestorePath.payments)/\(paymentId)"
        guard let current = try await store.get(Qattah.self, at: path) else {
            throw AdminError.blocked("This Qattah isn't there any more.")
        }
        guard let payment = current.payments?[paymentId] else {
            return try await takeBackMarkedPaid(report, receiptPath: receiptPath, path: path, received: received)
        }
        let before = payment.status
        let edit: @Sendable (inout Qattah) throws -> Void = { qattah in
            // Answered while the admin was deciding: what is saved with it would be wrong.
            guard qattah.payments?[paymentId]?.status == before else {
                throw AdminError.blocked("This payment was answered meanwhile. Nothing was changed.")
            }
            try Self.decidingQattah(paymentId, received: received, by: myId, reporter: reporter, at: now, in: &qattah)
        }
        let saved: Qattah
        if received {
            // The receipt keeps the reference and screenshot, as when the host confirms. It names the
            // host, who got the money, so it's under Received in their Payment history.
            let proof = payment.hasProof
                ? try? await store.get(QattahPaymentProof.self, at: FirestorePath.qattahPaymentProof(qattahId, paymentId))
                : nil
            let receipt = PaymentRecord(id: paymentId, payerId: payment.payerId, amount: payment.amount,
                                        method: payment.method, module: .qattah, groupId: qattahId,
                                        status: .succeeded, recordedBy: current.hostId,
                                        reference: proof?.reference, screenshotBase64: proof?.imageBase64)
            saved = try await store.update(Qattah.self, at: path,
                                           alsoCreating: BatchWrite(path: receiptPath, value: receipt),
                                           edit)
        } else if before == .confirmed {
            // Its receipt stays in Payment history, as Failed.
            saved = try await store.updateTogether(Qattah.self, at: path, PaymentRecord.self, at: receiptPath) { qattah, receipt in
                try edit(&qattah)
                receipt.status = .failed
            }
        } else {
            saved = try await store.update(Qattah.self, at: path, edit)
        }
        if before == .confirmed {
            await tellTakenBack(payerId: payment.payerId, amount: payment.amount, in: saved, paymentId: paymentId)
            return saved
        }
        let payer = await name(of: payment.payerId), host = await name(of: saved.hostId)
        let link = QattahPaymentService.paymentReference(paymentId)
        try? await notifications.send(to: [payment.payerId], kind: received ? .paymentReceived : .paymentDue, module: .qattah,
                                      title: "Benah's team decided \(Self.first(host)) \(received ? "received" : "didn't receive") your payment",
                                      body: received ? saved.title : "Check it, then record it again · \(saved.title)",
                                      groupId: saved.id, referenceId: link, from: myId)
        try? await notifications.send(to: [saved.hostId], kind: .paymentReceived, module: .qattah,
                                      title: "Benah's team decided you \(received ? "received" : "didn't receive") \(Self.first(payer))'s payment",
                                      body: saved.title, groupId: saved.id, referenceId: link, from: myId)
        await log(.decidePayment, target: .qattah, id: saved.id, name: saved.title, personId: payment.payerId, personName: payer,
                  note: "\(received ? "Received" : "Not received") by \(host)\(received && before == .rejected ? " (they had said it didn't arrive)" : ""), \(payment.amount.formatted())")
        return saved
    }

    /// The host tapped "Mark as paid" by mistake: only a cash receipt was saved, with no payment to answer.
    private func takeBackMarkedPaid(_ report: Report, receiptPath: String, path: String, received: Bool) async throws -> Qattah {
        guard !received else { throw AdminError.blocked("This payment already counts as paid.") }
        guard let receipt = try await store.get(PaymentRecord.self, at: receiptPath) else {
            throw AdminError.blocked("This payment isn't there any more.")
        }
        let myId = admin.id, reporter = report.reporterId
        let saved = try await store.updateTogether(Qattah.self, at: path, PaymentRecord.self, at: receiptPath) { qattah, receipt in
            try Self.markingNotPaid(&receipt, by: myId, reporter: reporter, in: &qattah)
        }
        await tellTakenBack(payerId: receipt.payerId, amount: receipt.amount, in: saved, paymentId: receipt.id)
        return saved
    }

    /// A payment that counted as paid doesn't any more: both are told, and it's in the action log.
    private func tellTakenBack(payerId: String, amount: Money, in qattah: Qattah, paymentId: String) async {
        let payer = await name(of: payerId), host = Self.first(await name(of: qattah.hostId))
        let link = QattahPaymentService.paymentReference(paymentId)
        let next = qattah.status == .open ? "Record it once you've paid" : "It's closed, so settle it with \(host)"
        try? await notifications.send(to: [payerId], kind: .paymentDue, module: .qattah,
                                      title: "Your payment was changed to not paid",
                                      body: "\(host) said it was marked by mistake. \(next) · \(qattah.title)",
                                      groupId: qattah.id, referenceId: link, from: admin.id)
        try? await notifications.send(to: [qattah.hostId], kind: .paymentReceived, module: .qattah,
                                      title: "\(Self.first(payer))'s payment was changed to not paid",
                                      body: qattah.title, groupId: qattah.id, referenceId: link, from: admin.id)
        await log(.decidePayment, target: .qattah, id: qattah.id, name: qattah.title, personId: payerId, personName: payer,
                  note: "Changed from paid to not paid, \(amount.formatted())")
    }

    nonisolated static func decidingQattah(_ paymentId: String, received: Bool, by adminId: String, reporter: String? = nil,
                                           at date: Date, in qattah: inout Qattah) throws {
        guard var p = qattah.payments?[paymentId] else { throw AdminError.blocked("This payment isn't there any more.") }
        guard qattah.canMark(p, received: received, admin: adminId, reporter: reporter) else {
            throw AdminError.blocked([qattah.hostId, p.payerId].contains(adminId)
                ? "You're part of this payment or host this Qattah, so another admin has to decide."
                : "This payment was answered or recorded again meanwhile. Nothing was changed.")
        }
        if received, !qattah.fits(p) { throw AdminError.blocked("This is more than they owe. Nothing was changed.") }
        let wasPaid = p.status == .confirmed
        p.status = received ? .confirmed : .rejected
        p.answeredAt = date
        p.answeredBy = adminId
        qattah.payments?[paymentId] = p
        qattah.paymentEdited = paymentId
        if received {
            qattah.paid[p.payerId] = (qattah.paid[p.payerId] ?? .zero) + p.amount
            qattah.lastPaymentId = paymentId
        } else if wasPaid {
            qattah.takeBackPaid(p.amount, from: p.payerId)
        }
    }

    nonisolated static func markingNotPaid(_ receipt: inout PaymentRecord, by adminId: String, reporter: String?,
                                           in qattah: inout Qattah) throws {
        guard qattah.canMarkNotPaid(receipt, admin: adminId, reporter: reporter) else {
            throw AdminError.blocked([qattah.hostId, receipt.payerId].contains(adminId)
                ? "You're part of this payment or host this Qattah, so another admin has to decide."
                : "This can't be changed to not paid any more. Nothing was changed.")
        }
        receipt.status = .failed
        qattah.paymentEdited = receipt.id
        qattah.takeBackPaid(receipt.amount, from: receipt.payerId)
    }

    nonisolated static func deciding(_ paymentId: String, received: Bool, by adminId: String, reporter: String? = nil,
                                     at date: Date, in jamiya: inout Jamiya) throws {
        guard var payment = jamiya.payments?[paymentId] else { throw AdminError.blocked("This payment isn't there any more.") }
        guard jamiya.canMark(payment, received: received, admin: adminId, reporter: reporter) else {
            throw AdminError.blocked([jamiya.hostId, payment.payerId, payment.receiverId, payment.memberId].contains(adminId)
                ? "You're part of this payment or host this Jam'iya, so another admin has to decide."
                : "This payment was answered or recorded again meanwhile. Nothing was changed.")
        }
        payment.status = received ? .confirmed : .rejected
        payment.answeredAt = date
        payment.answeredBy = adminId
        jamiya.payments?[paymentId] = payment
        jamiya.paymentEdited = paymentId
    }

    private func name(of userId: String) async -> String {
        (try? await store.get(AppUser.self, at: FirestorePath.user(userId)))?.fullName ?? "A member"
    }
    nonisolated private static func first(_ name: String) -> String {
        name == "A member" ? name : name.split(separator: " ").first.map(String.init) ?? name
    }

    /// Answers a question from Profile → Q&A → Ask a question, and tells the person.
    func reply(to report: Report, text: String, now: Date = .now) async throws {
        let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw AdminError.blocked("Write a reply first.") }
        let reply = String(answer.prefix(500))
        // Like a report: only the admin who took the question answers it.
        let current = try await store.get(Report.self, at: "\(FirestorePath.reports)/\(report.id)")
        guard current?.status == .open else { throw AdminError.blocked("This question was already answered.") }
        guard current?.handlerId == admin.id else {
            throw AdminError.blocked(current?.handlerId == nil
                ? "Take this question first."
                : "\(current?.handlerName ?? "Another admin") is answering this question.")
        }
        let me = (id: admin.id, name: admin.fullName)
        _ = try await store.update(Report.self, at: "\(FirestorePath.reports)/\(report.id)") { saved in
            saved.reply = reply
            saved.repliedAt = now
            saved.status = .resolved
            saved.outcome = .noAction
            saved.resolvedAt = now
            saved.resolvedById = me.id
            saved.resolvedByName = me.name
        }
        try? await notifications.send(to: [report.reporterId], kind: .general, module: nil,
                                      title: "Benah Team replied", body: reply,
                                      groupId: nil, referenceId: "question", from: admin.id)
        await log(.answerQuestion, target: .report, id: report.id, name: report.reason,
                  personId: report.reporterId, personName: report.reporterName,
                  note: String(reply.prefix(120)))
    }

    /// What a member sees in Q&A for a question closed without a reply.
    nonisolated static let closedQuestionText = "The Benah team closed this question without a reply."

    /// Spam, a test or a question asked twice: close it without answering. Nothing is
    /// deleted (there's always a record) and no notification is sent; in Profile → Q&A the
    /// member sees that it was closed, so it doesn't wait forever.
    func closeQuestion(_ report: Report, now: Date = .now) async throws {
        let current = try await store.get(Report.self, at: "\(FirestorePath.reports)/\(report.id)")
        guard current?.status == .open else { throw AdminError.blocked("This question was already answered.") }
        guard current?.handlerId == admin.id else { throw AdminError.blocked("Take this question first.") }
        let me = (id: admin.id, name: admin.fullName)
        _ = try await store.update(Report.self, at: "\(FirestorePath.reports)/\(report.id)") { saved in
            saved.reply = Self.closedQuestionText
            saved.repliedAt = now
            saved.status = .resolved
            saved.outcome = .noAction
            saved.adminNote = "Closed without a reply"
            saved.resolvedAt = now
            saved.resolvedById = me.id
            saved.resolvedByName = me.name
        }
        await log(.answerQuestion, target: .report, id: report.id, name: report.reason,
                  personId: report.reporterId, personName: report.reporterName, note: "Closed without a reply")
    }

    /// Ready answers for questions members often ask. The admin picks one, then can edit it.
    nonisolated static let savedReplies: [(title: String, text: String)] = [
        ("Benah doesn't move money",
         "Benah doesn't hold or send money. You pay each other outside the app (BenefitPay, bank transfer or cash) and record it in Benah, so everyone sees who paid."),
        ("How to join with a code",
         "Ask the host for the group's code, then open the feature's tab (Jam'iya, Lammah or Qattah) and tap Join with a code."),
        ("Why I can't create or join",
         "Your account may be restricted, or the feature may be paused for a short time. Your current groups and payments still work. You can see the reason in Profile."),
        ("Change my password",
         "Go to Profile → Privacy & security → Change password. If you forgot it, use Forgot your password? on the Log in screen."),
        ("A problem in a group",
         "Please use Report a problem in that group's menu (⋯). Choose the group or the person, and you can follow its progress there."),
    ]

    /// " Reason: …" from the note "Kept: …" (empty when the admin wrote nothing).
    /// The report is closed, so the person it was about can delete their account again.
    func releaseHold(_ reportId: String, groupId: String? = nil) async {
        try? await store.delete(at: FirestorePath.reportHold(reportId))
        guard let groupId, !groupId.isEmpty else { return }
        await updateGroupHold(groupId, closed: reportId)
    }

    /// The group's hold: kept while another report about it is still open (30 Dec, Sarah) or
    /// while it's under review (31 Dec), then removed so its host can delete it again.
    private func updateGroupHold(_ groupId: String, closed reportId: String? = nil) async {
        let reports = (try? await store.list(Report.self, in: FirestorePath.reports,
                                             whereField: "groupId", equals: groupId)) ?? []
        if let hold = try? await store.get(GroupHold.self, at: FirestorePath.groupHold(groupId)),
           reports.contains(where: { $0.id == hold.reportId && $0.status == .open && $0.id != reportId }) {
            return
        }
        if let next = reports.first(where: { $0.status == .open && $0.id != reportId && !$0.isAsk && !$0.isAppeal }) {
            try? await store.set(GroupHold(id: groupId, reportId: next.id), at: FirestorePath.groupHold(groupId))
            return
        }
        do {
            if try await store.get(GroupReview.self, at: FirestorePath.groupReview(groupId)) != nil {
                try await store.set(GroupHold(id: groupId, reportId: GroupHold.review), at: FirestorePath.groupHold(groupId))
            } else {
                try await store.delete(at: FirestorePath.groupHold(groupId))
            }
        } catch {
            // Couldn't check the review: the hold stays as it is.
        }
    }

    /// Accounts deleted in the last 30 days (Accounts → Users → Deleted). Older ones are removed.
    func recentlyDeleted(now: Date = .now) async -> [DeletedAccount] {
        let all = (try? await store.list(DeletedAccount.self, in: FirestorePath.deletedAccounts)) ?? []
        for old in all where !old.isRecent(now: now) {
            try? await store.delete(at: FirestorePath.deletedAccount(old.id))
        }
        return all.filter { $0.isRecent(now: now) }.sorted { $0.deletedAt > $1.deletedAt }
    }

    nonisolated static func appealReason(_ note: String?) -> String {
        guard let note, note.hasPrefix("Kept: ") else { return "" }
        return " Note from the team: " + String(note.dropFirst(6))
    }

    nonisolated static func resolving(_ report: inout Report, outcome: Report.Outcome, person: AppUser?,
                                      note: String?, at date: Date,
                                      by adminId: String? = nil, name adminName: String? = nil) {
        report.status = .resolved
        if let adminId {
            report.resolvedById = adminId
            report.resolvedByName = adminName
            // Resolved without "Take this report" first: the resolver handled it.
            if report.handlerId == nil {
                report.handlerId = adminId
                report.handlerName = adminName
            }
        }
        report.outcome = outcome
        report.adminNote = note
        report.resolvedAt = date
        if let person, outcome.needsPerson {
            report.aboutUserId = person.id
            report.aboutName = person.fullName
        }
    }

    /// Separate from a group review: atomically serialises assignment of all open reports
    /// about one group. Reports previously assigned before this ruleset can still be released.
    private struct GroupAdminLock: Codable, Sendable {
        var adminId: String
        var reportIds: [String]
        var editedReportId: String
    }

    private func editAssignment(_ report: Report, taking: Bool,
                                _ edit: @escaping @Sendable (inout Report) throws -> Void) async throws -> Report {
        let path = "\(FirestorePath.reports)/\(report.id)"
        guard let groupId = report.groupId, !groupId.isEmpty, !report.isAsk, !report.isAppeal else {
            return try await store.update(Report.self, at: path, edit)
        }
        let lockPath = "groupAdminLocks/\(groupId)"
        var lock = try await store.get(GroupAdminLock.self, at: lockPath)
        if taking {
            if let existing = lock, !existing.reportIds.isEmpty, existing.adminId != admin.id {
                throw AdminError.blocked("Another admin is handling a report about this group.")
            }
            if lock == nil || lock?.reportIds.isEmpty == true {
                lock = GroupAdminLock(adminId: admin.id, reportIds: [], editedReportId: report.id)
            }
            if lock?.reportIds.contains(report.id) == false { lock?.reportIds.append(report.id) }
        } else {
            // Old assignments may not have a lock yet. Release/resolve those normally.
            guard lock?.reportIds.contains(report.id) == true else {
                return try await store.update(Report.self, at: path, edit)
            }
            lock?.reportIds.removeAll { $0 == report.id }
        }
        guard var updated = lock else { throw AdminError.blocked("The report assignment couldn't be saved.") }
        updated.editedReportId = report.id
        // Firestore's rules check both sides of this atomic transaction, including if another
        // administrator took a different report between this read and the write.
        return try await store.update(Report.self, at: path,
                                      alsoCreating: BatchWrite(path: lockPath, value: updated), edit)
    }

    /// "Take this report": it moves to my Mine list and other admins see who has it.
    /// Fails if it's already resolved, another admin took it first, or another admin has a
    /// different open report about the same group (31 Dec: one admin at a time for a group).
    func take(_ report: Report) async throws -> Report {
        let me = (id: admin.id, name: admin.fullName)
        if let groupId = report.groupId, !groupId.isEmpty {
            let others = try await store.list(Report.self, in: FirestorePath.reports, whereField: "groupId", equals: groupId)
            if let held = GroupAdminAccess.heldByAnother(report, in: others, admin: me.id) {
                throw AdminError.blocked("\(held.handlerName ?? "Another admin") is handling another report about this group. You can take this one once they give theirs back or resolve it.")
            }
        }
        return try await editAssignment(report, taking: true) { saved in
            try Self.taking(&saved, by: me.id, name: me.name)
        }
    }

    nonisolated static func taking(_ report: inout Report, by adminId: String, name: String) throws {
        guard report.status == .open else {
            throw AdminError.blocked(report.isAsk ? "This question was already answered." : "This report is already resolved.")
        }
        if let other = report.handlerId, other != adminId {
            throw AdminError.blocked("\(report.handlerName ?? "Another admin") is already handling this \(report.noun).")
        }
        report.handlerId = adminId
        report.handlerName = name
    }

    /// "Give it back": back to New, for another admin to take.
    func release(_ report: Report) async throws -> Report {
        let myId = admin.id
        return try await editAssignment(report, taking: false) { saved in
            guard saved.status == .open, saved.handlerId == myId else { return }
            saved.handlerId = nil
            saved.handlerName = nil
        }
    }

    nonisolated static func warningText(report: Report, note: String?, to personId: String? = nil) -> String {
        let place = report.groupName.map { " in \($0)" } ?? ""
        // The admin's note may already end with "." or "!": don't add a second one.
        // Whoever reported their own mistake isn't told that someone reported them (31 Dec, Sarah).
        let isReporter = personId == report.reporterId
        var why = (note ?? (isReporter ? "" : report.reason)).trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = why.last, ".!?".contains(last) { why.removeLast() }
        why = AdminNoteTemplates.afterColon(why)
        let opening = isReporter ? "We looked at the report you sent\(place)" : "We received a report about you\(place)"
        return "\(opening)\(why.isEmpty ? "" : ": \(why)"). Please follow the group's rules. If it happens again, your account may be restricted."
    }

    /// The group a report is about, read fresh (nil if it was deleted).
    func group(for report: Report) async -> AdminGroup? {
        guard let id = report.groupId, let module = report.module else { return nil }
        switch module {
        case .jamiya:
            return (try? await store.get(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(id)")).map { AdminGroup(source: .jamiya($0)) }
        case .lammah:
            return (try? await store.get(Lammah.self, at: "\(FirestorePath.lammahs)/\(id)")).map { AdminGroup(source: .lammah($0)) }
        case .qattah:
            return (try? await store.get(Qattah.self, at: "\(FirestorePath.qattahs)/\(id)")).map { AdminGroup(source: .qattah($0)) }
        }
    }

    // MARK: - Manage (X5)

    /// Pauses or turns back on creating and joining in one feature.
    func setPaused(_ module: Module, _ paused: Bool, message: String) async throws {
        let current: FeatureStatus? = try? await store.get(FeatureStatus.self, at: FirestorePath.featureStatus)
        var status = current ?? FeatureStatus()
        status.set(module, paused: paused)
        let cleanMessage = Self.clean(message)
        if paused { status.message = cleanMessage } else if !status.anyPaused { status.message = nil }
        try await store.set(status, at: FirestorePath.featureStatus)
        await log(paused ? .pauseFeature : .resumeFeature, target: .app, id: module.rawValue,
                  name: module.displayName, note: paused ? cleanMessage : nil)
    }

    /// Emergency controls (28 Dec): pause creating and/or joining in one feature, for a
    /// reason (security → only new accounts; technical → everyone), until a time.
    /// Normal admins: 1 hour at most (the rules check it too).
    func setPause(_ module: Module, create: Bool, join: Bool, reason: PauseReason, note: String,
                  length: PauseLength, isSuperAdmin: Bool, onlyNew: Bool? = nil,
                  wantsLonger: Bool = false, wantsEveryone: Bool = false, now: Date = .now) async throws {
        guard create || join else { throw AdminError.blocked("Choose what to pause.") }
        guard isSuperAdmin || length == .hour else {
            throw AdminError.blocked("Only the super admin can pause for longer than 1 hour.")
        }
        let current: FeatureStatus? = try? await store.get(FeatureStatus.self, at: FirestorePath.featureStatus)
        var status = current ?? FeatureStatus()
        let cleanNote = Self.clean(note).map { String($0.prefix(140)) }
        var pause = ModulePause(create: create, join: join, until: length.end(from: now),
                                reason: reason, note: cleanNote, byName: admin.fullName,
                                startedAt: now, onlyNew: onlyNew)
        pause.byId = admin.id
        pause.wantsLonger = wantsLonger && !isSuperAdmin
        // Only the super admin stops everyone; another admin stops new accounts and asks.
        if !isSuperAdmin, !pause.onlyNewAccounts { pause.scope = "newAccounts"; pause.wantsEveryone = true }
        pause.wantsEveryone = pause.wantsEveryone || (wantsEveryone && !isSuperAdmin)
        status.setPause(module, pause)
        try await store.set(status, at: FirestorePath.featureStatus)
        let paused = status.pause(module)?.whatText(module) ?? module.displayName
        await log(.pauseFeature, target: .app, id: module.rawValue, name: module.displayName,
                  note: "\(paused) · \((status.pause(module)?.onlyNewAccounts ?? false) ? "new accounts" : "everyone") · \(length.title)"
                    + (cleanNote.map { " · \($0)" } ?? ""))
    }

    /// The super admin makes another admin's pause longer (their request, or after seeing it
    /// in the bell). Everything else about the pause stays the same.
    func extendPause(_ module: Module, length: PauseLength, now: Date = .now) async throws {
        let current: FeatureStatus? = try? await store.get(FeatureStatus.self, at: FirestorePath.featureStatus)
        var status = current ?? FeatureStatus()
        guard var pause = status.pause(module), pause.isActive(at: now) else {
            throw AdminError.blocked("This pause has already ended.")
        }
        pause.until = length.end(from: now)
        pause.wantsLonger = false
        status.setPause(module, pause)
        try await store.set(status, at: FirestorePath.featureStatus)
        await log(.pauseFeature, target: .app, id: module.rawValue, name: module.displayName,
                  note: "Made longer: \(length.title)" + (pause.byName.map { " · paused by \($0)" } ?? ""))
    }

    /// The super admin widens another admin's pause from new accounts to everyone.
    func pauseForEveryone(_ module: Module, now: Date = .now) async throws {
        let current: FeatureStatus? = try? await store.get(FeatureStatus.self, at: FirestorePath.featureStatus)
        var status = current ?? FeatureStatus()
        guard var pause = status.pause(module), pause.isActive(at: now) else {
            throw AdminError.blocked("This pause has already ended.")
        }
        pause.scope = "everyone"
        pause.wantsEveryone = false
        status.setPause(module, pause)
        try await store.set(status, at: FirestorePath.featureStatus)
        await log(.pauseFeature, target: .app, id: module.rawValue, name: module.displayName,
                  note: "Now for everyone" + (pause.byName.map { " · paused by \($0)" } ?? ""))
    }

    /// Ends a pause early (it also ends by itself at its time).
    func endPause(_ module: Module, now: Date = .now) async throws {
        let current: FeatureStatus? = try? await store.get(FeatureStatus.self, at: FirestorePath.featureStatus)
        var status = current ?? FeatureStatus()
        var pause = status.pause(module)
        pause?.create = false
        pause?.join = false
        pause?.endedAt = now
        status.setPause(module, pause)
        try await store.set(status, at: FirestorePath.featureStatus)
        await log(.resumeFeature, target: .app, id: module.rawValue, name: module.displayName, note: nil)
    }

    /// `important`: members can't close it, and it has no end time.
    func announce(title: String, body: String, endsAt: Date? = nil, important: Bool = false) async throws {
        guard let cleanTitle = Self.clean(title) else { throw AdminError.blocked("Write a title for the announcement.") }
        let entry = Announcement(id: store.newId(), title: String(cleanTitle.prefix(Announcement.longestTitle)),
                                 body: Self.clean(body) ?? "", adminId: admin.id, adminName: admin.fullName,
                                 endsAt: important ? nil : endsAt, important: important ? true : nil)
        try await store.create(entry, at: "\(FirestorePath.announcements)/\(entry.id)")
        await log(.announce, target: .app, id: entry.id, name: entry.title, note: important ? "Important" : nil)
    }

    /// Switches Important on or off while the announcement is showing. Returns the saved copy.
    func setImportant(_ isOn: Bool, for announcement: Announcement) async throws -> Announcement {
        let saved = try await store.update(Announcement.self, at: "\(FirestorePath.announcements)/\(announcement.id)") {
            guard $0.isShowing() else { throw AdminError.blocked("This announcement already ended.") }
            $0.setImportant(isOn)
        }
        await log(isOn ? .markImportant : .unmarkImportant, target: .app, id: saved.id, name: saved.title, note: nil)
        return saved
    }

    func end(_ announcement: Announcement) async throws {
        _ = try await store.update(Announcement.self, at: "\(FirestorePath.announcements)/\(announcement.id)") {
            $0.isActive = false
        }
        await log(.endAnnouncement, target: .app, id: announcement.id, name: announcement.title, note: nil)
    }

    // MARK: - Admins (super admin only)

    /// Turns another admin's access off (they can't open the admin screens or read any
    /// member data) or back on. Only the super admin may; the rules check it too.
    func setAdminAccess(_ isOn: Bool, for staff: AppUser) async throws {
        guard staff.id != admin.id else { throw AdminError.blocked("You can't deactivate your own admin account.") }
        let path = FirestorePath.admin(staff.id)
        let current = try await store.get(StaffRecord.self, at: path)
        guard current?.isSuperAdmin != true else { throw AdminError.blocked("The super admin can't be deactivated.") }
        _ = try await store.update(StaffRecord.self, at: path) { $0.active = isOn }
        await log(isOn ? .reactivateAdmin : .deactivateAdmin, target: .user, id: staff.id,
                  name: staff.fullName, note: nil)
    }

    /// The staff record of an admin, or nil (no document, or not allowed to read it).
    static func staffRecord(for userId: String, store: DataStore) async -> StaffRecord? {
        let saved = try? await store.get(StaffRecord.self, at: FirestorePath.admin(userId))
        return saved
    }

    /// Marks a message from the Benah team (a report's outcome, a warning, an appeal's
    /// decision): tapping it in Notifications shows the whole message instead of the group.
    nonisolated static let adminMessageReference = "adminMessage"

    /// Marks what an administrator did to a group (closed, deleted, removed a
    /// member), so the member's phone shows a banner. Tapping it opens the group.
    nonisolated static let adminActionReference = "adminAction"

    /// Also the ones sent before adminMessageReference existed (found by their title).
    nonisolated static func isBenahTeamMessage(_ n: AppNotification) -> Bool {
        n.referenceId == adminMessageReference
            || ["We looked at your report", "A warning from Benah", "We looked at your appeal",
                "Your appeal was looked at", "Your appeal was accepted"].contains(n.title)
    }

    // MARK: - Group under review

    /// A group with a problem: nobody new can join while an admin looks at it. The
    /// members are told, and see a banner in the group. Payments carry on.
    /// Its host can't delete it either, until the review ends (31 Dec).
    /// Only while someone new could get in: otherwise there's nothing to stop.
    func startReview(of group: AdminGroup) async throws {
        _ = try await reportToChange(group)
        guard group.takesNewPeople else { throw AdminError.blocked(Self.reviewNotNeeded) }
        // The hold first: a review never starts without it.
        if try await store.get(GroupHold.self, at: FirestorePath.groupHold(group.id)) == nil {
            try await store.set(GroupHold(id: group.id, reportId: GroupHold.review), at: FirestorePath.groupHold(group.id))
        }
        do {
            try await store.set(GroupReview(id: group.id, module: group.module, groupName: group.name, adminId: admin.id),
                                at: FirestorePath.groupReview(group.id))
        } catch {
            await updateGroupHold(group.id)   // no review, so no hold (unless it's reported)
            throw error
        }
        try? await notifications.send(to: group.memberIds, kind: .general, module: group.module,
                                      title: "\(group.name) is under review",
                                      body: "A Benah administrator is looking at this group."
                                        + (group.takesNewPeople ? " Nobody new can join for now." : "")
                                        + " Your payments and turns work as usual.",
                                      groupId: group.id, referenceId: Self.adminMessageReference, from: admin.id)
        await log(.startReview, target: AdminAction.Target(group.module), id: group.id, name: group.name, note: nil)
    }

    nonisolated static let reviewNotNeeded = "Nobody new can join this group any more, so there's nothing to stop."

    func endReview(of group: AdminGroup) async throws {
        _ = try await reportToChange(group)
        try await store.delete(at: FirestorePath.groupReview(group.id))
        await updateGroupHold(group.id)
        try? await notifications.send(to: group.memberIds, kind: .general, module: group.module,
                                      title: "\(group.name) is back to normal",
                                      body: "The Benah team finished looking at this group."
                                        + (group.takesNewPeople ? " People can join it again." : ""),
                                      groupId: group.id, referenceId: Self.adminMessageReference, from: admin.id)
        await log(.endReview, target: AdminAction.Target(group.module), id: group.id, name: group.name, note: nil)
    }

    // MARK: - Remind the host

    /// A payment report: asks the group's host to check that payment and confirm it if they
    /// received it. Admins never touch money, so this only sends a notification, once per report.
    func remindHost(about report: Report, host: String, groupName: String, now: Date = .now) async throws {
        let current = try await store.get(Report.self, at: "\(FirestorePath.reports)/\(report.id)")
        guard current?.status == .open else { throw AdminError.blocked("This report is already resolved.") }
        guard current?.handlerId == admin.id else { throw AdminError.blocked("Take this report first.") }
        guard current?.hostRemindedAt == nil else { throw AdminError.blocked("The host was already reminded.") }
        try await notifications.send(to: [host], kind: .general, module: report.module,
                                     title: report.reason == ReportReason.wrongAmount ? "Please check the amounts" : "Please check your group's details",
                                     body: Self.hostReminderText(report: report, groupName: groupName),
                                     groupId: report.groupId, referenceId: Self.hostCheckReference, from: admin.id)
        _ = try await store.update(Report.self, at: "\(FirestorePath.reports)/\(report.id)") { saved in
            saved.hostRemindedAt = now
        }
        await log(.remindHost, target: .report, id: report.id, name: report.reason,
                  personId: host, personName: nil, note: groupName)
    }

    /// Marks "please check" notifications, so they pop up on the host's phone (31 Dec, Sarah).
    nonisolated static let hostCheckReference = "hostCheck"

    /// What the host reads: short, said once (the title already says "Please check…").
    /// It doesn't say who reported it.
    nonisolated static func hostReminderText(report: Report, groupName: String) -> String {
        guard ReportReason.isPayment(report.reason) else {
            return "A member of \(groupName) says some details look wrong (name, dates, place or amounts)."
                + " Open the group and fix them if needed."
        }
        return "A member of \(groupName) says an amount or someone's share looks wrong."
            + " Open the group and fix it if needed."
    }

    /// Reports where asking the host to check first makes sense: a wrong amount or share, and
    /// wrong information (any group, Lammah too). Not when the host sent the report.
    nonisolated static func canRemindHost(_ report: Report, hostId: String?) -> Bool {
        guard let hostId, report.status == .open, report.hostRemindedAt == nil else { return false }
        return ReportReason.hostCanCheck(report.reason) && hostId != report.reporterId
    }

    // MARK: - Money taken by someone

    /// Benah never holds money, so it can't give it back. When an admin confirms a scam or
    /// someone not paying (a warning or a restriction), the reporter is told where to go:
    /// their bank, and the Anti-Economic Crimes Directorate (hotline 992). Benah's payment
    /// history is their record of what happened.
    nonisolated static func moneyAdvice(reason: String, outcome: Report.Outcome) -> String {
        guard reason == ReportReason.fakeProof || reason == ReportReason.notPaying,
              outcome != .noAction else { return "" }
        return " If you lost money, contact your bank straight away and report it to the"
            + " Anti-Economic Crimes Directorate on 992. The payments in Benah are your record of what happened."
    }

    // MARK: - Action log

    private func log(_ kind: AdminAction.Kind, target: AdminAction.Target, id: String, name: String,
                     personId: String? = nil, personName: String? = nil, note: String?) async {
        let entry = AdminAction(id: store.newId(), kind: kind, adminId: admin.id, adminName: admin.fullName,
                                target: target, targetId: id, targetName: name,
                                personId: personId, personName: personName,
                                note: note?.isEmpty == true ? nil : note)
        // The action already happened; a log that fails to save shouldn't undo it.
        try? await store.create(entry, at: "\(FirestorePath.adminLog)/\(entry.id)")
    }
}

extension AppSession {
    /// The admin actions, for the signed-in administrator (nil for members).
    var adminService: AdminService? {
        guard let me = currentUser, me.role == .admin else { return nil }
        return AdminService(store: store, notifications: notifications, admin: me)
    }
}
