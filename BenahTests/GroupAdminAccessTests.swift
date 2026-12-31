import XCTest
@testable import Benah

/// Admin powers in a reported group (31 Dec, Sarah).
final class GroupAdminAccessTests: XCTestCase {
    private func lammah() -> Lammah {
        Lammah(id: "l", title: "Beach day", hostId: "h", participantIds: ["h", "a", "b"],
               approach: .dateFirst, joinCode: "L-TEST1")
    }
    private func report(_ id: String, handler: String? = nil, status: Report.Status = .open) -> Report {
        var r = Report(id: id, reporterId: "a", reporterName: "Ali", module: .lammah, groupId: "l", reason: ReportReason.stranger)
        r.handlerId = handler
        r.handlerName = handler
        r.status = status
        return r
    }

    func testOnlyTheAdminWhoTookTheReportActs() throws {
        XCTAssertEqual(try GroupAdminAccess.reportId(for: AdminGroup(source: .lammah(lammah())), in: [report("r", handler: "me")], admin: "me"), "r")
        XCTAssertThrowsError(try GroupAdminAccess.reportId(for: AdminGroup(source: .lammah(lammah())), in: [report("r", handler: "x")], admin: "me"))
        XCTAssertThrowsError(try GroupAdminAccess.reportId(for: AdminGroup(source: .lammah(lammah())), in: [report("r")], admin: "me"), "take it first")
        XCTAssertThrowsError(try GroupAdminAccess.reportId(for: AdminGroup(source: .lammah(lammah())), in: [report("r", handler: "h")], admin: "h"), "in the Lammah")
    }

    func testWithoutAnOpenReport() throws {
        let closed = [report("r", handler: "x", status: .resolved)]
        XCTAssertNil(try GroupAdminAccess.reportId(for: AdminGroup(source: .lammah(lammah())), in: closed, admin: "me"))
    }

    func testTheSameInAQattahAndNotWhenNobodyReported() throws {
        let qattah = AdminGroup(source: .qattah(Qattah(id: "l", title: "Dinner", kind: .equal, hostId: "h", participantIds: ["h", "a"])))
        XCTAssertThrowsError(try GroupAdminAccess.reportId(for: qattah, in: [report("r", handler: "x")], admin: "me"))
        XCTAssertEqual(try GroupAdminAccess.reportId(for: qattah, in: [report("r", handler: "me")], admin: "me"), "r")
        XCTAssertNil(try GroupAdminAccess.reportId(for: qattah, in: [], admin: "me"))
    }

    func testRemovingTheLastOneToAnswerSettlesTheDate() {
        let day = BenahTime.today.addingTimeInterval(10 * 86400)
        let free = [DayTimes(day: BenahTime.startOfDay(day), parts: [.maghrib])]
        var l = lammah()
        l.candidateDates = [BenahTime.startOfDay(day)]
        l.placeTimes = free
        l.availability = ["h": free, "a": free]
        l.attendance = ["b": true]
        l.skippedIds = ["b"]
        l.staleAvailabilityIds = ["b"]
        let before = l
        AdminService.removing("b", from: &l)
        XCTAssertEqual(l.participantIds, ["h", "a"])
        XCTAssertNil(l.attendance?["b"])
        XCTAssertFalse(l.skipped.contains("b"))
        XCTAssertNotNil(l.confirmedDate, "only b was missing")
        XCTAssertNotNil(GroupAdminAccess.news(before: before, after: l))
        XCTAssertNil(GroupAdminAccess.news(before: l, after: l))
    }
}
