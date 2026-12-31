// AdminAccountsGroupsTests.swift
// Task X3 · Admin Accounts and Groups (Sarah Aljannusani).
// Checks finding people, timed restrictions, the Groups filters and what "Remove a member"
// takes away. These run without Firebase: press ⌘U.

import XCTest
@testable import Benah

final class AdminAccountsGroupsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func person(_ id: String, _ first: String, phone: String = "39123456",
                        role: AppUser.Role = .member, limitedUntil: Date?? = nil) -> AppUser {
        var user = AppUser(id: id, firstName: first, surname: "Ali", phone: phone)
        user.role = role
        if let until = limitedUntil {
            user.status = .limited
            user.restrictedUntil = until
        }
        return user
    }

    // MARK: - Accounts

    /// Deleted, then signed up again: only the active account shows. Everyone else stays.
    func testDeletedAccountMadeAgainShowsOnce() {
        let gone = [DeletedAccount(id: "old", name: "Noor Ali", deletedAt: now),
                    DeletedAccount(id: "x", name: "Khalid Ali", deletedAt: now),
                    DeletedAccount(id: "y", name: "Sara Hasan", deletedAt: now)]
        var noor = person("new", " noor")
        noor.createdAt = now.addingTimeInterval(3600)
        var khalid = person("k", "Khalid") // someone else, here before the deletion
        khalid.createdAt = now.addingTimeInterval(-3600)
        XCTAssertEqual(AdminAccountsViewModel.stillDeleted(gone, users: [noor, khalid]).map(\.id), ["x", "y"])
        XCTAssertEqual(AdminAccountsViewModel.stillDeleted(gone, users: []).count, 3)
        XCTAssertEqual(AdminAccountsViewModel.stillDeleted(gone, users: [person("y", "Renamed")]).map(\.id),
                       ["old", "x"], "the same login signed up again under another name")
    }

    func testSearchByNameNumberOrEmail() {
        var noor = person("n", "Noor", phone: "36001122")
        noor.email = "noor@example.com"
        let users = [noor, person("k", "Khalid", phone: "34550099")]
        XCTAssertEqual(AdminAccountsViewModel.filtered(users, filter: .all, search: "kha").map(\.id), ["k"])
        XCTAssertEqual(AdminAccountsViewModel.filtered(users, filter: .all, search: "3600 1122").map(\.id), ["n"])
        XCTAssertEqual(AdminAccountsViewModel.filtered(users, filter: .all, search: "+973 3455").map(\.id), ["k"])
        XCTAssertEqual(AdminAccountsViewModel.filtered(users, filter: .all, search: "NOOR@").map(\.id), ["n"])
        XCTAssertEqual(AdminAccountsViewModel.filtered(users, filter: .all, search: "").map(\.id), ["k", "n"],
                       "sorted by name")
    }

    func testRestrictedAndAdminFilters() {
        let users = [person("a", "Ali", limitedUntil: .some(nil)),               // until lifted
                     person("b", "Badr", limitedUntil: now.addingTimeInterval(3600)),  // 1 more hour
                     person("c", "Carol", limitedUntil: now.addingTimeInterval(-60)),  // ended
                     person("d", "Dana", role: .admin)]
        XCTAssertEqual(AdminAccountsViewModel.filtered(users, filter: .restricted, search: "", now: now).map(\.id), ["a", "b"])
        XCTAssertEqual(AdminAccountsViewModel.filtered(users, filter: .admins, search: "", now: now).map(\.id), ["d"])
        XCTAssertEqual(AdminAccountsViewModel.statusText(for: users[2], now: now), "Active", "a timed restriction ends by itself")
        XCTAssertEqual(AdminAccountsViewModel.statusText(for: users[3], now: now), "Admin")
    }

    func testRestrictionLengths() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Bahrain")!
        XCTAssertEqual(RestrictionLength.week.end(from: now, calendar: calendar), now.addingTimeInterval(7 * 86_400))
        XCTAssertEqual(RestrictionLength.month.end(from: now, calendar: calendar), now.addingTimeInterval(30 * 86_400))
        XCTAssertNil(RestrictionLength.untilLifted.end(from: now))
    }

    /// 7 and 30 days end by themselves exactly on time; "Until lifted" never does.
    func testTimedRestrictionEndsByItself() throws {
        for length in [RestrictionLength.week, .month] {
            var user = person("a", "Ali")
            let end = try XCTUnwrap(length.end(from: now))
            AdminService.restricting(&user, until: end)
            XCTAssertTrue(user.isLimited(at: now), "restricted straight away")
            XCTAssertTrue(user.isLimited(at: end.addingTimeInterval(-1)), "still restricted a second before")
            XCTAssertFalse(user.isLimited(at: end), "active again at the end time")
        }
        var user = person("a", "Ali")
        AdminService.restricting(&user, until: RestrictionLength.untilLifted.end(from: now))
        XCTAssertTrue(user.isLimited(at: now.addingTimeInterval(10 * 365 * 86_400)), "ten years later, still restricted")
    }

    /// The next pause or announcement to end is the one the open screens wait for.
    func testNextEndOfPausesAndAnnouncements() {
        func post(_ id: String, ends: TimeInterval?) -> Announcement {
            Announcement(id: id, title: id, body: "", adminId: "s", adminName: "Sarah",
                         endsAt: ends.map(now.addingTimeInterval))
        }
        func pause(_ until: TimeInterval) -> ModulePause {
            ModulePause(create: true, join: true, until: now.addingTimeInterval(until), reason: .technical,
                        note: nil, byName: nil, startedAt: now)
        }
        var status = FeatureStatus()
        XCTAssertNil(FeatureFlags.nextEnd(status, [post("forever", ends: nil), post("over", ends: -60)], now: now))
        status.setPause(.qattah, pause(3600))
        XCTAssertEqual(FeatureFlags.nextEnd(status, [post("day", ends: 86_400)], now: now), now.addingTimeInterval(3600))
        XCTAssertEqual(FeatureFlags.nextEnd(status, [post("soon", ends: 60)], now: now), now.addingTimeInterval(60))
        status.setPause(.qattah, pause(-1))
        XCTAssertEqual(FeatureFlags.nextEnd(status, [post("day", ends: 86_400)], now: now), now.addingTimeInterval(86_400))
    }

    func testRestrictThenLift() {
        var user = person("a", "Ali")
        user.restrictionNote = "Old reason saved on the profile"
        AdminService.restricting(&user, until: nil)
        XCTAssertTrue(user.isLimited(at: now))
        XCTAssertNil(user.restrictionNote, "the reason is private: never on the public profile")
        AdminService.lifting(&user)
        XCTAssertFalse(user.isLimited(at: now))
        XCTAssertNil(user.restrictedUntil)
        XCTAssertNil(user.restrictionNote)
    }

    func testRestrictionReasonLivesInItsOwnDocument() {
        XCTAssertEqual(FirestorePath.restriction("ali"), "restrictions/ali")
        let saved = AccountRestriction(id: "ali", note: "Fake name", adminId: "sarah")
        XCTAssertEqual(saved.note, "Fake name")
        XCTAssertEqual(saved.adminId, "sarah")
    }

    func testNotesAreTrimmedAndEmptyIsNil() {
        XCTAssertNil(AdminService.clean("   \n"))
        XCTAssertEqual(AdminService.clean("  Spam  "), "Spam")
        XCTAssertEqual(AdminService.clean(String(repeating: "a", count: 300))?.count, 200)
    }

    // MARK: - Groups

    private func jamiya(_ id: String, _ status: Jamiya.Status, members: [String] = ["h", "a", "b"]) -> Jamiya {
        var j = Jamiya(id: id, name: "Family \(id)", hostId: "h", memberIds: members, memberCount: 5,
                       monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1")
        j.status = status
        return j
    }

    func testPhasesInEachFeaturesWords() {
        XCTAssertEqual(AdminGroup(source: .jamiya(jamiya("1", .active))).phase, .active)
        XCTAssertEqual(GroupPhase.active.title(for: .jamiya), "Running")
        XCTAssertEqual(GroupPhase.waiting.title(for: .lammah), "Planning")
        XCTAssertEqual(GroupPhase.finished.title(for: .qattah), "Closed")
        XCTAssertEqual(GroupPhase.phases(for: .qattah), [.active, .finished])

        var q = Qattah(id: "q", title: "Dinner", kind: .equal, hostId: "h", participantIds: ["h"])
        XCTAssertEqual(AdminGroup(source: .qattah(q)).phase, .active)
        q.status = .closed
        XCTAssertEqual(AdminGroup(source: .qattah(q)).phase, .finished)
    }

    func testGroupsFilterByFeaturePhaseAndSearch() {
        let groups = [AdminGroup(source: .jamiya(jamiya("1", .active))),
                      AdminGroup(source: .jamiya(jamiya("2", .waiting))),
                      AdminGroup(source: .qattah(Qattah(id: "q", title: "Dinner", kind: .equal,
                                                        hostId: "h", participantIds: ["h"])))]
        let names = ["h": "Noor Ahmed"]
        XCTAssertEqual(AdminGroupsViewModel.filtered(groups, module: .jamiya, phase: nil, search: "", names: names).count, 2)
        XCTAssertEqual(AdminGroupsViewModel.filtered(groups, module: .jamiya, phase: .waiting, search: "", names: names).map(\.id), ["2"])
        XCTAssertEqual(AdminGroupsViewModel.filtered(groups, module: .qattah, phase: nil, search: "noor", names: names).map(\.id), ["q"],
                       "finds a group by its host's name")
        XCTAssertTrue(AdminGroupsViewModel.filtered(groups, module: .qattah, phase: nil, search: "family", names: names).isEmpty)
    }

    func testOpenReportsCountedPerGroup() {
        func report(_ id: String, group: String?, open: Bool) -> Report {
            Report(id: id, reporterId: "r", reporterName: "Maryam", module: .jamiya, groupId: group,
                   groupName: nil, aboutUserId: nil, aboutName: nil, reason: "Late",
                   status: open ? .open : .resolved)
        }
        let counts = AdminGroupsViewModel.reportCounts([report("1", group: "g", open: true),
                                                        report("2", group: "g", open: true),
                                                        report("3", group: "g", open: false),
                                                        report("4", group: nil, open: true)])
        XCTAssertEqual(counts, ["g": 2])
    }

    func testRemovingFromAJamiyaFreesTheirTurn() {
        var j = jamiya("1", .active)
        j.turns = ["h": 1, "a": 2, "b": 3]
        j.paidThisRound = ["a": true]
        j.invitedIds = ["a"]
        AdminService.removing("a", from: &j)
        XCTAssertEqual(j.memberIds, ["h", "b"])
        XCTAssertNil(j.turns["a"])
        XCTAssertNil(j.paidThisRound["a"])
        XCTAssertEqual(j.invitedIds, [])
        XCTAssertEqual(AdminGroup(source: .jamiya(jamiya("w", .waiting))).removableIds, ["a", "b"], "the host is never removable")
    }

    func testOnlyAWaitingJamiyaCanLoseAMember() {
        XCTAssertTrue(AdminGroup(source: .jamiya(jamiya("w", .waiting))).canRemoveMembers)
        XCTAssertFalse(AdminGroup(source: .jamiya(jamiya("r", .active))).canRemoveMembers, "turns and payouts depend on everyone")
        XCTAssertFalse(AdminGroup(source: .jamiya(jamiya("f", .completed))).canRemoveMembers)
    }

    func testARunningJamiyaIsNotClosed() {
        XCTAssertTrue(AdminGroup(source: .jamiya(jamiya("w", .waiting))).canClose)
        XCTAssertFalse(AdminGroup(source: .jamiya(jamiya("r", .active))).canClose)
        XCTAssertTrue(AdminGroup(source: .qattah(Qattah(id: "q", title: "Dinner", kind: .equal,
                                                       hostId: "h", participantIds: ["h"]))).canClose)
    }

    func testOneSentenceSaysWhy() {
        XCTAssertEqual(AdminGroup(source: .jamiya(jamiya("r", .active))).manageSummary(superAdmin: true)?.hasPrefix("Running"), true)
    }

    func testNothingIsExplainedWhenEverythingIsAllowed() {
        XCTAssertNil(AdminGroup(source: .jamiya(jamiya("w", .waiting))).manageSummary(superAdmin: true))
        let lammah = AdminGroup(source: .lammah(Lammah(id: "l", title: "Beach day", hostId: "h", participantIds: ["h", "a"],
                                                       approach: .dateFirst, joinCode: "L-TEST1")))
        XCTAssertNil(lammah.manageSummary(superAdmin: true))
        XCTAssertFalse(lammah.reviewEffect.contains("payments"), "a Lammah has none")
        var gift = Qattah(id: "q", title: "Gift", kind: .flexible, hostId: "h", participantIds: ["h", "a"])
        XCTAssertNil(AdminGroup(source: .qattah(gift)).manageSummary(superAdmin: true))
        XCTAssertTrue(AdminGroup(source: .qattah(gift)).reviewEffect.contains("ayments"))
        gift.paid = ["a": Money(dinars: 1)]
        XCTAssertNotNil(AdminGroup(source: .qattah(gift)).manageSummary(superAdmin: true), "it can't be deleted")
        XCTAssertNil(AdminGroup(source: .qattah(gift)).manageSummary(superAdmin: false), "no Delete, so nothing about it")
    }

    func testACollectionIsExplainedAsACollection() {
        var q = Qattah(id: "q", title: "Gift", kind: .target, hostId: "h", participantIds: ["h", "a", "b"])
        q.target = Money(dinars: 50)
        q.paid = ["a": Money(dinars: 10)]
        let group = AdminGroup(source: .qattah(q))
        XCTAssertTrue(group.manageSummary(superAdmin: true)?.hasPrefix("A collection") == true)
        XCTAssertTrue(group.canClose, "nobody owes a set amount")
        XCTAssertFalse(group.canDelete, "a paid into it")
        XCTAssertEqual(group.removableIds, ["b"], "a gave money, so a stays")
    }

    func testDeleteOnlyBeforeMoneyMoves() {
        XCTAssertTrue(AdminGroup(source: .jamiya(jamiya("w", .waiting))).canDelete)
        XCTAssertFalse(AdminGroup(source: .jamiya(jamiya("r", .active))).canDelete)
        var q = Qattah(id: "q", title: "Dinner", kind: .equal, hostId: "h", participantIds: ["h", "a"])
        q.paid = ["h": Money(dinars: 5)]
        XCTAssertTrue(AdminGroup(source: .qattah(q)).canDelete, "only the host paid")
        q.paid["a"] = Money(dinars: 5)
        XCTAssertFalse(AdminGroup(source: .qattah(q)).canDelete)
    }

    func testRemovingFromALammahTakesTheirVotes() {
        var l = Lammah(id: "l", title: "Beach day", hostId: "h", participantIds: ["h", "a"], invitedIds: ["a"],
                       approach: .dateFirst, joinCode: "L-TEST1")
        l.dateVotes = ["a": now]
        l.venueVotes = ["a": "v1"]
        AdminService.removing("a", from: &l)
        XCTAssertEqual(l.participantIds, ["h"])
        XCTAssertTrue(l.invitedIds.isEmpty)
        XCTAssertTrue(l.dateVotes.isEmpty)
        XCTAssertTrue(l.venueVotes.isEmpty)
    }

    func testInAQattahOnlySomeoneWhoNeitherPaidNorOwesIsRemoved() throws {
        var q = Qattah(id: "q", title: "Dinner", kind: .equal, hostId: "h", participantIds: ["h", "a", "b", "c"])
        q.shares = ["h": Money(dinars: 5), "a": Money(dinars: 5), "c": Money(dinars: 5)]
        q.paid = ["a": Money(dinars: 5)]
        let group = AdminGroup(source: .qattah(q))
        XCTAssertEqual(group.removableIds, ["b"], "a paid, c still owes, h is the host")
        XCTAssertTrue(group.owes("c"))
        XCTAssertNotNil(group.closeBlockedReason, "c still owes the host")
        do {
            try AdminService.removing("c", from: &q)
            XCTFail("someone who owes can't be removed")
        } catch {
            XCTAssertEqual(error as? AdminError, .owesMoney)
        }
        do {
            try AdminService.removing("a", from: &q)
            XCTFail("someone who paid can't be removed")
        } catch {
            XCTAssertEqual(error as? AdminError, .hasPaid)
        }
        XCTAssertEqual(q.participantIds, ["h", "a", "b", "c"], "nothing changed")
        try AdminService.removing("b", from: &q)
        XCTAssertEqual(q.participantIds, ["h", "a", "c"])
        XCTAssertNil(q.shares["b"])
    }

    func testMemberDetailLine() {
        var j = jamiya("1", .active)
        j.turns = ["c": 1, "h": 2, "a": 3]
        j.currentRound = 1
        j.paidThisRound = ["h": true]
        let group = AdminGroup(source: .jamiya(j))
        XCTAssertEqual(AdminGroupDetailViewModel.memberDetail("h", in: group), "Host · Round 2")
        XCTAssertEqual(AdminGroupDetailViewModel.memberDetail("a", in: group), "Round 3")
        XCTAssertEqual(AdminGroupDetailViewModel.memberBadge("h", in: group)?.text, "Paid")
        XCTAssertEqual(AdminGroupDetailViewModel.memberBadge("a", in: group)?.text, "Unpaid")
    }

    // Super admin (task X3): who sees every admin's actions, and who is turned off.
    func testStaffRecordSuperAdminAndTurnedOff() {
        XCTAssertEqual(FirestorePath.admin("sarah"), "admins/sarah")
        let normal = StaffRecord(name: "Benah Admin · Gina")
        XCTAssertFalse(normal.isSuperAdmin)
        XCTAssertTrue(normal.isActive, "No 'active' field means the admin is on")
        XCTAssertTrue(StaffRecord(superAdmin: true).isSuperAdmin)
        XCTAssertFalse(StaffRecord(active: false).isActive)
        XCTAssertEqual(AdminAction(id: "1", kind: .deactivateAdmin, adminId: "s", adminName: "Sarah A",
                                   target: .user, targetId: "g", targetName: "Gina").title,
                       "Deactivated an admin")
    }

    func testDeactivatedFilterShowsOnlyDeactivatedAdmins() {
        let users = [person("g", "Ghufran", role: .admin), person("f", "Fatima", role: .admin),
                     person("m", "Maryam")]
        XCTAssertEqual(AdminAccountsViewModel.filtered(users, filter: .deactivated, search: "",
                                                       deactivated: ["g", "m"]).map(\.id), ["g"])
        XCTAssertFalse(AccountFilter.tabs.contains(.deactivated), "A filter inside Admins, not a tab")
    }
}
