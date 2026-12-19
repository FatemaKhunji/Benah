// AdminReportsManageTests.swift
// Tasks X2 (Reports) and X5 (Manage), Sarah Aljannusani. Run with ⌘U, no Firebase needed.

import XCTest
@testable import Benah

final class AdminReportsManageTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func report(_ id: String, open: Bool = true, hoursAgo: Double = 0, resolvedHoursAgo: Double? = nil) -> Report {
        Report(id: id, reporterId: "r", reporterName: "Maryam", module: .jamiya, groupId: "g",
               groupName: "Family circle", aboutUserId: nil, aboutName: nil, reason: "A payment problem",
               status: open ? .open : .resolved,
               createdAt: base.addingTimeInterval(-hoursAgo * 3600),
               resolvedAt: resolvedHoursAgo.map { base.addingTimeInterval(-$0 * 3600) })
    }

    // MARK: Reports

    func testOpenAndResolvedListsNewestFirst() {
        let reports = [report("old", hoursAgo: 5), report("new", hoursAgo: 1),
                       report("doneEarly", open: false, hoursAgo: 9, resolvedHoursAgo: 8),
                       report("doneLate", open: false, hoursAgo: 9, resolvedHoursAgo: 2)]
        XCTAssertEqual(AdminReportsView.filtered(reports, .open).map(\.id), ["new", "old"])
        XCTAssertEqual(AdminReportsView.filtered(reports, .resolved).map(\.id), ["doneLate", "doneEarly"],
                       "resolved: the most recently resolved first")
    }

    func testResolvingRecordsOutcomeAndWho() {
        var r = report("1")
        let ali = AppUser(id: "ali", firstName: "Ali", surname: "Hasan", phone: "36001122")
        AdminService.resolving(&r, outcome: .warning, person: ali, note: "Late twice", at: base)
        XCTAssertEqual(r.status, .resolved)
        XCTAssertEqual(r.outcome, .warning)
        XCTAssertEqual(r.aboutUserId, "ali")
        XCTAssertEqual(r.aboutName, "Ali Hasan")
        XCTAssertEqual(r.adminNote, "Late twice")
        XCTAssertEqual(r.resolvedAt, base)
    }

    func testNoActionDoesNotNameAnyone() {
        var r = report("1")
        let ali = AppUser(id: "ali", firstName: "Ali", surname: "Hasan", phone: "36001122")
        AdminService.resolving(&r, outcome: .noAction, person: ali, note: nil, at: base)
        XCTAssertNil(r.aboutUserId)
        XCTAssertFalse(Report.Outcome.noAction.needsPerson)
        XCTAssertTrue(Report.Outcome.restrict.needsPerson)
    }

    func testWarningSaysWhereAndWhy() {
        let text = AdminService.warningText(report: report("1"), note: nil)
        XCTAssertTrue(text.contains("Family circle"))
        XCTAssertTrue(text.contains("A payment problem"), "without a note, the reason is used")
        XCTAssertTrue(AdminService.warningText(report: report("1"), note: "Didn't pay twice").contains("Didn't pay twice"))
    }

    // MARK: Manage

    func testPausingOneFeatureLeavesTheOthers() {
        var status = FeatureStatus()
        XCTAssertFalse(status.anyPaused)
        status.set(.lammah, paused: true)
        XCTAssertTrue(status.isPaused(.lammah))
        XCTAssertFalse(status.isPaused(.jamiya))
        XCTAssertFalse(status.isPaused(.qattah))
        XCTAssertTrue(status.anyPaused)
        status.set(.lammah, paused: false)
        XCTAssertFalse(status.anyPaused)
    }

    func testActionLogLine() {
        let entry = AdminAction(id: "1", kind: .removeMember, adminId: "a", adminName: "Benah Admin",
                                target: .jamiya, targetId: "g", targetName: "Family circle",
                                personId: "n", personName: "Noor Ahmed", note: "Fake name")
        XCTAssertEqual(entry.title, "Removed a member")
        XCTAssertEqual(AdminActionLogView.line(for: entry), "By Benah Admin · Noor Ahmed · Family circle · Fake name")
    }
}
