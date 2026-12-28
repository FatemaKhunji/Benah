// AdminOverviewTests.swift
// Task X1 · Admin Overview (Sarah Aljannusani).
// Checks the Overview's rules: which reports are "open", the average time to resolve,
// and the weeks on the "Last 5 weeks" chart. These run without Firebase: press ⌘U.

import XCTest
@testable import Benah

final class AdminOverviewTests: XCTestCase {
    private let hour: TimeInterval = 3600
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func report(_ id: String, open: Bool = true, at offsetHours: Double = 0,
                        resolvedAfter hours: Double? = nil, about: String? = nil,
                        group: String? = nil) -> Report {
        let created = base.addingTimeInterval(offsetHours * hour)
        return Report(id: id, reporterId: "r", reporterName: "Maryam", module: .lammah,
                      groupId: nil, groupName: group, aboutUserId: nil, aboutName: about,
                      reason: "Didn't pay", status: open ? .open : .resolved,
                      createdAt: created,
                      resolvedAt: hours.map { created.addingTimeInterval($0 * hour) })
    }

    // MARK: - Newest open reports

    func testOnlyOpenReportsNewestFirst() {
        let reports = [report("old", at: 0), report("done", open: false, at: 5), report("new", at: 3)]
        XCTAssertEqual(AdminOverviewViewModel.newestOpen(reports, limit: 5).map(\.id), ["new", "old"])
    }

    func testNewestOpenStopsAtLimit() {
        let reports = (0..<8).map { report("r\($0)", at: Double($0)) }
        XCTAssertEqual(AdminOverviewViewModel.newestOpen(reports, limit: 5).count, 5)
        XCTAssertEqual(AdminOverviewViewModel.newestOpen(reports, limit: 5).first?.id, "r7")
    }

    // MARK: - Subtitle

    func testSubtitleNamesPersonAndGroup() {
        let r = report("a", about: "Ali Hasan", group: "Beach day")
        XCTAssertEqual(AdminOverviewViewModel.subtitle(for: r), "About Ali Hasan · Beach day")
    }

    func testSubtitleFallsBackToReporter() {
        XCTAssertEqual(AdminOverviewViewModel.subtitle(for: report("a")), "From Maryam")
    }

    // MARK: - Average time to resolve

    func testAverageUsesOnlyResolvedReports() {
        let reports = [report("a", open: false, resolvedAfter: 4),
                       report("b", open: false, resolvedAfter: 8),
                       report("c")]
        XCTAssertEqual(AdminOverviewViewModel.averageResolveHours(reports, now: base) ?? -1, 6, accuracy: 0.001)
    }

    func testAverageLeavesOutQuestionsAppealsAndOldReports() {
        var question = report("q", open: false, resolvedAfter: 100); question.isQuestion = true
        var appeal = report("p", open: false, resolvedAfter: 100); appeal.reason = ReportReason.appeal
        let old = report("o", open: false, at: -24 * 60, resolvedAfter: 100)   // 60 days ago
        let fresh = report("f", open: false, resolvedAfter: 2)
        let counted = AdminOverviewViewModel.reportsForAverage([question, appeal, old, fresh], now: base)
        XCTAssertEqual(counted.map(\.id), ["f"])
        XCTAssertEqual(AdminOverviewViewModel.averageResolveHours([question, appeal, old, fresh], now: base) ?? -1, 2,
                       accuracy: 0.001)
    }

    func testNoAverageWhenNothingResolved() {
        XCTAssertNil(AdminOverviewViewModel.averageResolveHours([report("a")]))
    }

    func testDurationText() {
        XCTAssertEqual(AdminOverviewViewModel.durationText(hours: 0.5), "30 min")
        XCTAssertEqual(AdminOverviewViewModel.durationText(hours: 6.2), "6 h")
        XCTAssertEqual(AdminOverviewViewModel.durationText(hours: 50), "2 days")
    }

    // MARK: - Weeks on the chart

    func testFiveWeeksEndingThisWeekStartingMonday() {
        let cal = AdminOverviewViewModel.weekCalendar
        let starts = AdminOverviewViewModel.weekStarts(endingAt: base, count: 5)
        XCTAssertEqual(starts.count, 5)
        XCTAssertTrue(starts.allSatisfy { cal.component(.weekday, from: $0) == 2 })   // Monday
        XCTAssertLessThanOrEqual(starts.last!, base)
        XCTAssertGreaterThan(starts.last!.addingTimeInterval(7 * 24 * hour), base)
        XCTAssertEqual(starts.first!.addingTimeInterval(4 * 7 * 24 * hour), starts.last!)
    }

    func testWeeklyCountsPutEachDateInItsWeek() {
        let starts = AdminOverviewViewModel.weekStarts(endingAt: base, count: 2)
        let dates = [starts[0].addingTimeInterval(hour),          // first week
                     starts[1].addingTimeInterval(-hour),         // still the first week
                     starts[1],                                   // second week
                     starts[1].addingTimeInterval(8 * 24 * hour)] // after both weeks
        XCTAssertEqual(AdminOverviewViewModel.weeklyCounts(dates, weekStarts: starts), [2, 1])
    }
}
