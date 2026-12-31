// QattahCardsTests.swift
// The numbers on the Qattah home cards, and what a Qattah notification says on the device.

import XCTest
@testable import Benah

final class QattahCardsTests: XCTestCase {
    private func qattah(_ kind: Qattah.Kind, people: [String] = ["host", "sara", "ali"]) -> Qattah {
        Qattah(id: "q", title: "Dinner", kind: kind, hostId: "host", participantIds: people)
    }

    // MARK: Cards

    func testASplitCountsOnlyPeopleWhoOweSomething() {
        var q = qattah(.custom, people: ["host", "sara", "ali", "noor"])
        q.total = Money(fils: 10_000)
        q.shares = ["host": Money(fils: 4000), "sara": Money(fils: 6000), "ali": .zero]
        q.paid = ["host": Money(fils: 4000)]
        XCTAssertEqual(q.peopleCounted, ["host", "sara"])
        XCTAssertEqual(q.peopleDone, ["host"])
        XCTAssertEqual(q.fundedPercent, 40)
        XCTAssertEqual(q.peopleText, "1 of 2 paid")
    }

    func testAReceiptCountsEveryoneUntilTheyChoose() throws {
        var q = qattah(.itemised)
        q.items = [ReceiptItem(id: "a", name: "Pizza", unitPrice: Money(fils: 3000), quantity: 3)]
        q.total = Money(fils: 9000)
        XCTAssertEqual(q.peopleCounted.count, 3)
        XCTAssertTrue(q.peopleDone.isEmpty)
        q.paid["sara"] = try q.choose(["a": ReceiptItem.partsPerPiece], by: "sara")
        XCTAssertEqual(q.peopleDone, ["sara"])
        XCTAssertEqual(q.fundedPercent, 33, "rounded down")
    }

    func testCollectionsCountContributors() {
        var q = qattah(.target)
        q.target = Money(fils: 30_000)
        q.paid = ["sara": Money(fils: 15_000), "ali": .zero]
        XCTAssertEqual(q.peopleDone, ["sara"])
        XCTAssertEqual(q.fundedPercent, 50)
        XCTAssertEqual(q.peopleText, "1 of 3 contributed")
        XCTAssertNil(qattah(.flexible).fundedPercent, "no goal, so no bar")
    }

    // MARK: Notifications on the device

    private func note(_ kind: AppNotification.Kind, _ title: String, _ body: String = "",
                      module: Module = .qattah) -> AppNotification {
        AppNotification(id: "n", kind: kind, module: module, title: title, body: body, groupId: "q")
    }

    func testQattahNotificationsNameQattahAndSayWhatToDo() {
        let new = DeviceNotificationContent.make(for: note(.paymentDue, "Sara Ali added you to Dinner", "Choose what you had and pay."))
        XCTAssertEqual(new?.title, "New Qattah")
        XCTAssertEqual(new?.body, "Sara Ali added you to Dinner. Choose what you had and pay.")
        XCTAssertEqual(DeviceNotificationContent.make(for: note(.reminder, "x"))?.title, "Qattah reminder")
        XCTAssertEqual(DeviceNotificationContent.make(for: note(.general, "x"))?.title, "Qattah update")
    }

    func testAmountsStayOffTheLockScreen() {
        let paid = DeviceNotificationContent.make(for: note(.paymentReceived, "Sara Ali paid for Dinner", "They paid BHD 5.000."))
        XCTAssertEqual(paid?.title, "Qattah payment")
        XCTAssertEqual(paid?.body, "Sara Ali paid for Dinner")
        XCTAssertEqual(DeviceNotificationContent.make(for: note(.paymentDue, "BHD 5 lunch", "Help reach BHD 30.000."))?.body,
                       "Open Benah to see the details.")
    }

    func testAdministratorNotesStayOffTheLockScreen() {
        XCTAssertNil(DeviceNotificationContent.make(for: note(.general, "A warning from Benah", "Reason")))
        XCTAssertFalse(DeviceNotificationContent.isShown(note(.general, "We looked at your report", "Reason")))
        XCTAssertEqual(DeviceNotificationContent.make(for: note(.general, "Dinner was closed", "Reason: spam"))?.body, "Dinner was closed")
    }

    func testOtherModulesAreUnchanged() {
        for module in [Module.jamiya, .lammah] {
            for kind in [AppNotification.Kind.paymentDue, .general, .paymentReceived] {
                // A Jam'iya payment has its own banner (never a Qattah headline).
                if module == .jamiya, kind == .paymentReceived { continue }
                XCTAssertNil(DeviceNotificationContent.make(for: note(kind, "x", module: module)))
                XCTAssertFalse(DeviceNotificationContent.isShown(note(kind, "x", module: module)))
            }
            // Reminders have their own banner too.
            XCTAssertEqual(DeviceNotificationContent.make(for: note(.reminder, "x", module: module))?.title, "Reminder")
        }
        XCTAssertEqual(DeviceNotificationContent.make(for: note(.paymentReceived, "x", module: .jamiya))?.title, "Payment update")
        XCTAssertTrue(DeviceNotificationContent.isShown(note(.paymentReceived, "x", module: .jamiya)))
        XCTAssertEqual(DeviceNotificationContent.make(for: note(.invitation, "x", module: .jamiya))?.title, "New Jam'iya invitation")
    }

    // MARK: Closing once someone has paid

    private func dinner(paid: [String: Money]) -> Qattah {
        Qattah(id: "q", title: "Dinner", kind: .equal, hostId: "host", participantIds: ["host", "sara", "ali"],
               total: Money(fils: 3000),
               shares: ["host": Money(fils: 1000), "sara": Money(fils: 1000), "ali": Money(fils: 1000)], paid: paid)
    }

    func testHostClosesFreelyUntilSomeonePays() throws {
        var qattah = dinner(paid: ["host": Money(fils: 1000)])
        XCTAssertEqual(qattah.stillToAgree, [])
        try qattah.close()
        XCTAssertEqual(qattah.status, .closed)
    }

    func testWhoPaidMustAgreeBeforeClosing() throws {
        var qattah = dinner(paid: ["host": Money(fils: 1000), "sara": Money(fils: 1000)])
        XCTAssertEqual(qattah.stillToAgree, ["sara"])
        XCTAssertThrowsError(try qattah.close())
        XCTAssertThrowsError(try qattah.answerClose(true, by: "sara")) // not asked yet
        try qattah.askToClose()
        XCTAssertThrowsError(try qattah.answerClose(true, by: "ali")) // hasn't paid
        XCTAssertNotNil(qattah.nextCloseRequest())
        try qattah.answerClose(true, by: "sara")
        XCTAssertEqual(qattah.status, .closed, "the last yes closes it")
    }

    func testItClosesOnlyWithTheLastYes() throws {
        var qattah = dinner(paid: ["sara": Money(fils: 500), "ali": Money(fils: 500)])
        XCTAssertFalse(qattah.everyoneAgreedToClose, "nobody asked")
        try qattah.askToClose()
        try qattah.answerClose(true, by: "sara")
        XCTAssertEqual(qattah.status, .open)
        var saved = qattah
        try saved.answerClose(true, by: "ali", closing: false)
        XCTAssertEqual(saved.status, .open)
        XCTAssertTrue(saved.everyoneAgreedToClose, "the host's app closes this one")
        try qattah.answerClose(true, by: "ali")
        XCTAssertEqual(qattah.status, .closed)
    }

    func testOneNoKeepsItOpen() throws {
        var qattah = dinner(paid: ["sara": Money(fils: 1000), "ali": Money(fils: 500)])
        try qattah.askToClose()
        try qattah.answerClose(true, by: "sara")
        try qattah.answerClose(false, by: "ali")
        XCTAssertNil(qattah.closeRequestedAt)
        XCTAssertEqual(qattah.stillToAgree, ["sara", "ali"])
        XCTAssertThrowsError(try qattah.close())
    }

    func testOnlyAFlexibleCollectionEndsWithoutAsking() throws {
        let paid = ["sara": Money(fils: 500)]
        for kind in Qattah.Kind.allCases {
            var qattah = dinner(paid: paid)
            qattah.kind = kind
            qattah.target = kind == .target ? Money(fils: 3000) : nil
            XCTAssertEqual(qattah.stillToAgree, kind == .flexible ? [] : ["sara"], "\(kind)")
        }
        var flexible = dinner(paid: paid)
        flexible.kind = .flexible
        flexible.closeRequestedAt = .now // asked by an older version of the app
        XCTAssertFalse(flexible.mustAnswerClose("sara"))
        try flexible.close()
        XCTAssertEqual(flexible.status, .closed)
    }

    func testFullyPaidClosesWithoutAsking() {
        let all = Money(fils: 1000)
        XCTAssertEqual(dinner(paid: ["host": all, "sara": all, "ali": all]).stillToAgree, [])
    }
}
