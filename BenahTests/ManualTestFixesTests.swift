// ManualTestFixesTests.swift
// Regression tests for the four issues found in manual testing (Dec 10, 2026):
//   1. Create Jam'iya calendar opened a month ahead (January instead of December)
//   2–3. Contacts permission states, limited access, duplicate contacts
//   4. Pending invitations counted as "In progress" on Home

import UIKit
import XCTest
import Contacts
@testable import Benah

final class ManualTestFixesTests: XCTestCase {
    private let deviceZones = ["Asia/Bahrain", "Europe/London", "America/Los_Angeles",
                               "Asia/Tokyo", "Pacific/Kiritimati", "Pacific/Pago_Pago"]
    private var savedZone: TimeZone!

    override func setUp() { super.setUp(); savedZone = NSTimeZone.default }
    override func tearDown() { NSTimeZone.default = savedZone; super.tearDown() }

    private func bh(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        BenahTime.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func jamiya(_ id: String = "j", status: Jamiya.Status = .waiting, members: [String] = ["host", "me"],
                        invited: [String] = [], created: Date = .now) -> Jamiya {
        var j = Jamiya(id: id, name: "Family \(id)", hostId: "host", memberIds: members, memberCount: 5,
                       monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1", startDate: bh(2026, 12, 10))
        j.status = status
        j.invitedIds = invited
        j.createdAt = created
        return j
    }

    // MARK: 1 · Calendar opens on tomorrow, in Bahrain

    func testDefaultStartDateIsTomorrowNotNextMonth() {
        for zone in deviceZones {
            NSTimeZone.default = TimeZone(identifier: zone)!
            let start = Jamiya.defaultStartDate(now: bh(2026, 12, 10, 9, 30))
            XCTAssertEqual(start, bh(2026, 12, 11), "\(zone): Dec 11 2026 00:00 Bahrain, not Jan 2027")
            let c = BenahTime.calendar.dateComponents([.year, .month], from: start)
            XCTAssertEqual(c.year, 2026)
            XCTAssertEqual(c.month, 12)
        }
    }

    func testDefaultStartDateFollowsBahrainMidnightNotThePhone() {
        for zone in deviceZones {
            NSTimeZone.default = TimeZone(identifier: zone)!
            // At 23:59 on the 10th in Bahrain tomorrow is the 11th; one minute later it's the 12th.
            XCTAssertEqual(Jamiya.defaultStartDate(now: bh(2026, 12, 10, 23, 59)), bh(2026, 12, 11), zone)
            XCTAssertEqual(Jamiya.defaultStartDate(now: bh(2026, 12, 11, 0, 0)), bh(2026, 12, 12), zone)
            // New Year in Bahrain (21:00 UTC on Dec 31).
            XCTAssertEqual(Jamiya.defaultStartDate(now: bh(2027, 1, 1, 0, 30)), bh(2027, 1, 2), zone)
        }
    }

    func testPickedStartDateDrivesPaymentAndPayoutDates() {
        // Today allowed; picking another day moves every round (month ends kept).
        var j = jamiya(status: .active)
        j.startDate = bh(2026, 12, 10)
        XCTAssertEqual(j.date(ofRound: 1), bh(2026, 12, 10))
        XCTAssertEqual(j.lastPayoutDate, bh(2027, 4, 10))
        j.startDate = bh(2027, 1, 31)
        XCTAssertEqual(j.date(ofRound: 2), bh(2027, 2, 28))
        XCTAssertEqual(j.date(ofRound: 3), bh(2027, 3, 31))
        XCTAssertEqual(j.paymentDayOfMonth, 31)
    }

    // MARK: 2–3 · Contacts permission

    func testContactsPermissionStates() {
        XCTAssertEqual(PhoneContacts.access(for: .notDetermined), .notAsked)
        XCTAssertEqual(PhoneContacts.access(for: .denied), .denied)
        XCTAssertEqual(PhoneContacts.access(for: .restricted), .denied)
        XCTAssertEqual(PhoneContacts.access(for: .limited), .limited, "limited is its own state, not 'all'")
        XCTAssertEqual(PhoneContacts.access(for: .authorized), .allowed)
    }

    func testSameNumberSavedTwiceIsListedOnce() {
        let rows = PhoneContacts.rows(from: [
            (id: "1", name: "Huda Ali", numbers: ["+973 3912 3456", "17001234"]),
            (id: "2", name: "Huda (work)", numbers: ["0097339123456"]),   // same mobile again
            (id: "3", name: "", numbers: ["3555 0000"]),                   // no name: shows the number
            (id: "4", name: "Ahmed", numbers: ["123"]),                    // not a Bahrain number
        ])
        XCTAssertEqual(rows.map(\.phone).sorted(), ["17001234", "35550000", "39123456"])
        XCTAssertEqual(rows.filter { $0.phone == "39123456" }.count, 1)
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, "unique row ids")
        XCTAssertEqual(rows.first { $0.phone == "35550000" }?.name, "35550000")
    }

    // MARK: 4 · Invitations on Home

    func testInvitationIsItsOwnGroupUntilAccepted() {
        let invite = jamiya(invited: ["me"])
        XCTAssertEqual(invite.listGroup(for: "me"), .invitation)
        XCTAssertEqual(invite.listGroup(for: "host"), .waiting, "the host sees it waiting")
        var accepted = invite
        accepted.invitedIds = []
        XCTAssertEqual(accepted.listGroup(for: "me"), .waiting)
        XCTAssertEqual(jamiya(status: .active).listGroup(for: "me"), .active)
        XCTAssertEqual(jamiya(status: .completed).listGroup(for: "me"), .completed)
    }

    func testHomeKeepsInvitationsOutOfInProgress() {
        let all = [jamiya("inv", invited: ["me"], created: .now),
                   jamiya("wait"),
                   jamiya("act", status: .active),
                   jamiya("done", status: .completed)]
        let split = HomeViewModel.split(all, me: "me")
        XCTAssertEqual(split.invitations.map(\.id), ["inv"])
        XCTAssertEqual(split.running.map(\.id), ["wait", "act"], "invitations and completed are not in progress")
        // The host of the same group has no invitation: for them it's waiting.
        XCTAssertEqual(HomeViewModel.split(all, me: "host").invitations, [])
    }

    func testInvitationRowOnHome() {
        let row = HomeActivity(invitation: jamiya("inv", invited: ["me"]), hostName: "Huda Ali")
        XCTAssertEqual(row.badge, "Invitation")
        XCTAssertEqual(row.badgeTone, .info)
        XCTAssertEqual(row.jamiyaId, "inv", "tapping opens it to accept or decline")
        XCTAssertTrue(row.subtitle.hasPrefix("Huda Ali invited you"))
        XCTAssertNotEqual(row.id, HomeActivity(jamiya: jamiya("inv"), me: "me").id)
    }
}

// MARK: - Invite list shows each person once

final class InviteListDedupeTests: XCTestCase {
    private func row(_ card: String, _ phone: String, _ name: String = "X") -> PhoneContact {
        PhoneContact(id: "\(card)-\(phone)", name: name, phone: phone, contactId: card)
    }

    func testCardWithSeveralNumbersNotOnBenahIsListedOnce() {
        let rows = [row("daniel", "55553514"), row("daniel", "55555270"), row("daniel", "54787672"),
                    row("anna", "55228243")]
        let shown = PhoneContacts.displayRows(rows) { _ in nil }
        XCTAssertEqual(shown.map(\.contactId), ["daniel", "anna"])
    }

    func testBenahAccountIsListedOnceAndItsCardsOtherNumbersAreHidden() {
        let onBenah = ["55228243": "huda"]
        let rows = [row("anna", "17000000"), row("anna", "55228243"),
                    row("anna-copy", "55228243"), row("kate", "55553695")]
        let shown = PhoneContacts.displayRows(rows) { onBenah[$0] }
        XCTAssertEqual(shown.map(\.id), ["anna-55228243", "kate-55553695"],
                       "Huda once (not twice from two cards), Anna's landline hidden, Kate once")
    }

    // MARK: Searching a number: "not on Benah" only when the search really ended that way

    func testANumberSearchTellsFailedFromNotOnBenah() async {
        let sara = AppUser(id: "sara", firstName: "Sara", surname: "Ali", phone: "39000000")
        let offline = NSError(domain: "FIRFirestoreErrorDomain", code: 14)
        let denied = NSError(domain: "FIRFirestoreErrorDomain", code: 7)
        let found = await PhoneContacts.lookUp(owner: { "sara" }, profile: { _ in sara })
        XCTAssertEqual(found, .found(sara))
        let nobody = await PhoneContacts.lookUp(owner: { nil }, profile: { _ in sara })
        XCTAssertEqual(nobody, .notOnBenah)
        let noProfile = await PhoneContacts.lookUp(owner: { "sara" }, profile: { _ in nil })
        XCTAssertEqual(noProfile, .notOnBenah)
        let failed = await PhoneContacts.lookUp(owner: { throw offline }, profile: { _ in sara })
        XCTAssertEqual(failed, .failed)
        let failedLater = await PhoneContacts.lookUp(owner: { "sara" }, profile: { _ in throw offline })
        XCTAssertEqual(failedLater, .failed)
        let hidden = await PhoneContacts.lookUp(owner: { "sara" }, profile: { _ in throw denied })
        XCTAssertEqual(hidden, .notOnBenah)
    }

    // MARK: - Home and the bell (28 Dec 2026)

    func testAPlaceVoteThatIsNotOpenNeedsOnlyTheHost() {
        var lammah = Lammah(id: "l", title: "Picnic", hostId: "host", participantIds: ["host", "sara"],
                            approach: .dateFirst, joinCode: "L-TEST1")
        lammah.stage = .venueVote
        let host = HomeActivity(lammah: lammah, me: "host"), sara = HomeActivity(lammah: lammah, me: "sara")
        XCTAssertEqual([host.badge, host.subtitle], ["Add places", "Add places to vote on"])
        XCTAssertEqual([sara.badge, sara.subtitle], ["Planning", "Waiting for places to vote on"])
        XCTAssertEqual([host.needsAction, sara.needsAction], [true, false])

        lammah.venueVoteOpen = true
        XCTAssertEqual(HomeActivity(lammah: lammah, me: "sara").badge, "Voting")
        XCTAssertTrue(HomeActivity(lammah: lammah, me: "sara").needsAction)
        lammah.venueVotes = ["sara": "v1"]
        XCTAssertFalse(HomeActivity(lammah: lammah, me: "sara").needsAction)
        lammah.revoteIds = ["sara"]
        XCTAssertTrue(HomeActivity(lammah: lammah, me: "sara").needsAction, "asked to vote again")
    }

    func testTheBellShowsTheSendersInitialsNeverAnAdmins() {
        let names = ["f": "Fatima Ahmed", "admin": "Sarah Admin"]
        func initials(_ kind: AppNotification.Kind, _ title: String, from: String?, reference: String? = nil,
                      names: [String: String]) -> String? {
            AppNotification(id: "n", kind: kind, module: .jamiya, title: title, body: "", referenceId: reference, fromUserId: from)
                .personName(in: names)?.initials
        }
        XCTAssertEqual(initials(.paymentReceived, "Fatima recorded a payment", from: "f", names: names), "FA")
        XCTAssertNil(initials(.paymentReceived, "Fatima recorded a payment", from: "f", names: [:]), "loading: the icon")
        XCTAssertNil(initials(.paymentReceived, "Fatima recorded a payment", from: nil, names: names), "old: the icon")
        // Benah's team decided: the icon, never the admin who sent it (31 Dec, Sarah).
        for title in ["Fatima's payment was changed to not paid", "Your payment was changed to not paid",
                      "Benah's team decided you received Fatima's payment"] {
            XCTAssertNil(initials(.paymentReceived, title, from: "f", names: names), title)
        }
        XCTAssertNil(initials(.paymentReceived, "Benah's team decided you received Ali's payment", from: "admin", names: names))
        XCTAssertNil(initials(.paymentReceived, "Hello", from: "admin", reference: AdminService.adminMessageReference, names: names))
        XCTAssertEqual(initials(.joinRequest, "Huda Kamal wants to join Familia", from: nil, names: [:]), "HK")
        XCTAssertEqual(initials(.paymentReceived, "Huda Kamal paid for Dinner", from: nil, names: [:]), "HK")
        XCTAssertEqual(initials(.paymentReceived, "Huda Kamal marked you as paid in Dinner", from: "x", names: [:]), "HK")
        XCTAssertNil(initials(.reminder, "Fatima covered your payment", from: "f", names: names), "not about a person before either")
    }

    // MARK: - A bank's PDF receipt (31 Dec)

    func testAPDFReceiptBecomesAPicture() throws {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let pdf = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            UIColor.black.setFill()
            context.fill(CGRect(x: 200, y: 300, width: 200, height: 200))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        try pdf.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let picture = try XCTUnwrap(PaymentScreenshot.image(fromFile: url))
        XCTAssertGreaterThan(picture.size.height, 1400, "large enough to read")
        XCTAssertEqual(picture.size.width / picture.size.height, page.width / page.height, accuracy: 0.01)
        XCTAssertNotNil(PaymentScreenshot.jpeg(from: picture))
        XCTAssertGreaterThan(try brightness(of: picture, x: 0.05, y: 0.05), 240, "white, not black")
        XCTAssertLessThan(try brightness(of: picture, x: 0.5, y: 0.47), 15, "what's on the page is drawn")
    }

    func testAFileThatIsNoPictureIsRefused() {
        XCTAssertNil(PaymentScreenshot.firstPage(ofPDF: Data("not a pdf".utf8)))
    }

    private func brightness(of image: UIImage, x: CGFloat, y: CGFloat) throws -> UInt8 {
        let cg = try XCTUnwrap(image.cgImage)
        let spot = CGRect(x: CGFloat(cg.width) * x, y: CGFloat(cg.height) * y, width: 1, height: 1).integral
        let one = try XCTUnwrap(cg.cropping(to: spot))
        var value: UInt8 = 0
        let context = CGContext(data: &value, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        try XCTUnwrap(context).draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return value
    }
}
