// BenahScheduleTests.swift
// Jam'iya dates and deadlines: always in Bahrain time, whatever zone the phone is in.
// Month ends, leap years and year changes included.

import XCTest
@testable import Benah

final class BenahScheduleTests: XCTestCase {
    /// Phone time zones the same answers must hold in (UTC−8 … UTC+14).
    private let deviceZones = ["Asia/Bahrain", "Europe/London", "America/Los_Angeles",
                               "Asia/Tokyo", "Pacific/Kiritimati", "Pacific/Pago_Pago"]
    private var savedZone: TimeZone!

    override func setUp() {
        super.setUp()
        savedZone = NSTimeZone.default
    }

    override func tearDown() {
        NSTimeZone.default = savedZone
        super.tearDown()
    }

    // MARK: - Helpers

    /// A moment given in Bahrain wall-clock time.
    private func bh(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ s: Int = 0) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }

    private func jamiya(start: Date?, members: Int = 5, status: Jamiya.Status = .active, round: Int = 1) -> Jamiya {
        var j = Jamiya(id: "j", name: "Test", hostId: "a", memberIds: (0..<members).map { "u\($0)" },
                       memberCount: members, monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1",
                       startDate: start)
        j.status = status
        j.currentRound = round
        return j
    }

    private func ymd(_ date: Date) -> String {
        let c = BenahTime.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02d %02d:%02d:%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
    }

    /// Runs `body` once per device time zone.
    private func inEveryZone(_ body: (String) throws -> Void) rethrows {
        for zone in deviceZones {
            NSTimeZone.default = TimeZone(identifier: zone)!
            try body(zone)
        }
    }

    // MARK: - Time zone

    func testBahrainIsUTCPlus3AllYear() {
        XCTAssertEqual(BenahTime.timeZone.identifier, "Asia/Bahrain")
        XCTAssertEqual(BenahTime.timeZone.secondsFromGMT(for: bh(2027, 1, 15)), 3 * 3600)
        XCTAssertEqual(BenahTime.timeZone.secondsFromGMT(for: bh(2027, 7, 15)), 3 * 3600)
    }

    func testDueDateIsEndOfBahrainDayAsAnAbsoluteMoment() throws {
        try inEveryZone { zone in
            let j = jamiya(start: bh(2027, 3, 5))
            XCTAssertEqual(ymd(j.dueDate(ofRound: 1)), "2027-03-05 23:59:59", zone)
            // 23:59:59 Bahrain = 20:59:59 UTC, the same moment on every phone.
            XCTAssertEqual(j.dueDate(ofRound: 1).timeIntervalSince1970,
                           ISO8601DateFormatter().date(from: "2027-03-05T20:59:59Z")!.timeIntervalSince1970, zone)
        }
    }

    // MARK: - Month ends, leap years, year change

    func testStartOn31stFollowsMonthEndsWithoutDrifting() throws {
        try inEveryZone { zone in
            let j = jamiya(start: bh(2027, 1, 31), members: 6)
            let days = (1...6).map { ymd(j.date(ofRound: $0)).prefix(10) }
            XCTAssertEqual(days, ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31", "2027-06-30"], zone)
        }
    }

    func testLeapYearFebruary29() throws {
        try inEveryZone { zone in
            let fromJan31 = jamiya(start: bh(2028, 1, 31), members: 3)
            XCTAssertEqual(ymd(fromJan31.date(ofRound: 2)).prefix(10), "2028-02-29", zone)
            let fromFeb29 = jamiya(start: bh(2028, 2, 29), members: 13)
            XCTAssertEqual(ymd(fromFeb29.date(ofRound: 2)).prefix(10), "2028-03-29", zone)
            XCTAssertEqual(ymd(fromFeb29.date(ofRound: 13)).prefix(10), "2029-02-28", zone)
        }
    }

    func testYearTransition() throws {
        try inEveryZone { zone in
            let j = jamiya(start: bh(2026, 11, 30), members: 4)
            let days = (1...4).map { ymd(j.date(ofRound: $0)).prefix(10) }
            XCTAssertEqual(days, ["2026-11-30", "2026-12-30", "2027-01-30", "2027-02-28"], zone)
            XCTAssertEqual(ymd(j.dueDate(ofRound: 2)), "2026-12-30 23:59:59", zone)
        }
    }

    func testLastPayoutAndPaymentDay() {
        let j = jamiya(start: bh(2027, 8, 31), members: 24)
        XCTAssertEqual(j.paymentDayOfMonth, 31)
        XCTAssertEqual(ymd(j.lastPayoutDate).prefix(10), "2029-07-31")
    }

    // MARK: - Late, reminders, start

    func testNobodyIsLateUntilTheBahrainDayEnds() throws {
        try inEveryZone { zone in
            var j = jamiya(start: bh(2027, 3, 5))
            j.paidThisRound = ["u1": true]
            XCTAssertFalse(j.isLate("u0", now: bh(2027, 3, 5, 23, 59, 59)), zone)
            XCTAssertTrue(j.isLate("u0", now: bh(2027, 3, 6, 0, 0, 0)), zone)
            XCTAssertFalse(j.isLate("u1", now: bh(2027, 3, 9)), "paid members are never late (\(zone))")
        }
    }

    func testAutomaticNoticeWindows() throws {
        try inEveryZone { zone in
            let j = jamiya(start: bh(2027, 3, 5))
            XCTAssertEqual(j.noticeDue(now: bh(2027, 3, 3, 23, 59, 59)), .none, zone)
            XCTAssertEqual(j.noticeDue(now: bh(2027, 3, 4, 0, 0, 0)), .dueTomorrow, zone)
            XCTAssertEqual(j.noticeDue(now: bh(2027, 3, 5, 0, 0, 0)), .dueToday, zone)
            XCTAssertEqual(j.noticeDue(now: bh(2027, 3, 5, 23, 59, 59)), .dueToday, zone)
            XCTAssertEqual(j.noticeDue(now: bh(2027, 3, 6, 0, 0, 1)), .missed, zone)
            XCTAssertEqual(jamiya(start: bh(2027, 3, 5), status: .waiting).noticeDue(now: bh(2027, 3, 6)), .none, zone)
        }
    }

    func testRoundTwoDeadlineAfterRoundTransitionOnMonthEnd() throws {
        try inEveryZone { zone in
            let j = jamiya(start: bh(2027, 1, 31), round: 2)
            XCTAssertEqual(ymd(j.dueDate(ofRound: j.currentRound)), "2027-02-28 23:59:59", zone)
            XCTAssertEqual(j.noticeDue(now: bh(2027, 2, 27, 12)), .dueTomorrow, zone)
            XCTAssertFalse(j.isLate("u0", now: bh(2027, 2, 28, 23)), zone)
            XCTAssertTrue(j.isLate("u0", now: bh(2027, 3, 1, 0, 0, 1)), zone)
        }
    }

    func testStartsInTextCountsBahrainDays() throws {
        try inEveryZone { zone in
            let j = jamiya(start: bh(2027, 3, 5), status: .waiting)
            XCTAssertEqual(j.startsInText(now: bh(2027, 3, 4, 23, 30)), "Starts tomorrow", zone)
            XCTAssertEqual(j.startsInText(now: bh(2027, 3, 5, 0, 1)), "Starts today", zone)
            XCTAssertEqual(j.startsInText(now: bh(2027, 2, 23, 1)), "Starts in 10 days", zone)
        }
    }

    func testIsDueToStartFromBahrainMidnight() throws {
        try inEveryZone { zone in
            let j = jamiya(start: bh(2027, 3, 5), members: 3, status: .waiting, round: 0)
            XCTAssertFalse(j.isDueToStart(now: bh(2027, 3, 4, 23, 59, 59)), zone)
            XCTAssertTrue(j.isDueToStart(now: bh(2027, 3, 5, 0, 0, 0)), zone)
            var notFull = j
            notFull.memberIds = ["u0", "u1"]
            XCTAssertFalse(notFull.isDueToStart(now: bh(2027, 3, 6)), "needs every member (\(zone))")
        }
    }

    // MARK: - Picking and showing days

    func testPickedDayIsStoredAsBahrainMidnight() throws {
        try inEveryZone { zone in
            // The date picker shows Bahrain days; whatever moment it returns that day maps to 00:00 Bahrain.
            XCTAssertEqual(ymd(BenahTime.sameDayInBahrain(bh(2027, 6, 1, 15, 42))), "2027-06-01 00:00:00", zone)
        }
    }

    func testShownDayDoesNotShiftOnAPhoneAbroad() {
        let due = bh(2027, 3, 5)   // 00:00 Bahrain = 13:00 on 4 March in Los Angeles
        NSTimeZone.default = TimeZone(identifier: "America/Los_Angeles")!
        let shown = due.formatted(Date.FormatStyle.dateTime.day().month(.defaultDigits).year().inBahrain.locale(Locale(identifier: "en_US_POSIX")))
        XCTAssertEqual(shown, "3/5/2027")
        var phoneInLA = Date.FormatStyle.dateTime.day().month(.defaultDigits).year().locale(Locale(identifier: "en_US_POSIX"))
        phoneInLA.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        XCTAssertEqual(due.formatted(phoneInLA), "3/4/2027", "control: in the phone's own zone the day would shift")
        XCTAssertEqual(due.formatted(phoneInLA.inBahrain), "3/5/2027", "inBahrain fixes it")
    }
}
