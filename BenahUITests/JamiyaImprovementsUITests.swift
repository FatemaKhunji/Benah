// JamiyaImprovementsUITests.swift
// Reminder bell, turn swap requests before the start, and local device notifications,
// tapped through the real screens on the LOCAL emulators (demo mode: never the real
// project, SMS or data). Run order matters (alphabetical): test1 → test2 → test3.
// For a fresh seed: xcrun simctl keychain booted reset (see BENAH_PROJECT.md).

import XCTest

final class JamiyaImprovementsUITests: XCTestCase {
    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-BenahEmulatorDemo", "-permissionsAsked", "YES"]
    }

    // MARK: Helpers

    private func launchToHome() {
        app.launch()
        let hello = app.staticTexts["Hello, Fatima"]
        if !hello.waitForExistence(timeout: 25) {
            app.terminate()
            app.launch()
        }
        XCTAssertTrue(hello.waitForExistence(timeout: 25), "Home loads for the demo account")
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func label(containing text: String, in root: XCUIApplication? = nil) -> XCUIElement {
        (root ?? app).descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func openJamiya(_ name: String) {
        let tabs = app.buttons.matching(NSPredicate(format: "label == %@", "Jam'iya"))
        XCTAssertTrue(tabs.firstMatch.waitForExistence(timeout: 10))
        tabs.element(boundBy: tabs.count - 1).tap()
        let row = label(containing: name)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(name) is listed")
        row.tap()
    }

    /// iOS asks once; the app asks only at a meaningful moment (here: after a swap request).
    private func allowNotificationsIfAsked() -> Bool {
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 6) { allow.tap(); return true }
        return false
    }

    // MARK: 1 · Reminder bell

    func test1_HostRemindsPendingMemberWithBellAndCooldown() {
        launchToHome()
        XCTAssertFalse(springboard.buttons["Allow"].waitForExistence(timeout: 3),
                       "no notification permission prompt at launch")
        openJamiya("Office Circle")
        // Like Messages: swipe the invited member's row left to reveal the round bell.
        let huda = app.staticTexts["Huda Ali"]
        XCTAssertTrue(huda.waitForExistence(timeout: 10), "invited member listed")
        huda.swipeLeft()
        let bell = button("Remind Huda Ali")
        XCTAssertTrue(bell.waitForExistence(timeout: 5), "bell revealed by the swipe")
        XCTAssertTrue(button("Remove Huda Ali").exists, "red trash beside the bell")
        XCTAssertFalse(button("Remind Fatima Demo").exists, "no bell for the host")
        shot("Swipe shows bell and trash")

        bell.tap()
        let sentOrSoon = NSPredicate(format: "label CONTAINS 'Reminder sent to Huda' OR label CONTAINS 'You reminded Huda'")
        XCTAssertTrue(app.descendants(matching: .any).matching(sentOrSoon).firstMatch.waitForExistence(timeout: 10))
        shot("Reminder sent toast")

        sleep(4) // let the toast go
        huda.swipeLeft()
        bell.tap()
        XCTAssertTrue(label(containing: "You reminded Huda").waitForExistence(timeout: 10), "30-minute limit message")
        XCTAssertTrue(label(containing: "You can remind again in").exists)
        shot("Reminder cooldown message")
    }

    // MARK: 2 · Swap requests before the start

    func test2_RequestSwapFromChooseTurnThenAcceptIncomingRequest() throws {
        launchToHome()
        openJamiya("Weekend Circle")
        let more = button("Group options")
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        shot("Waiting room with incoming swap request")
        more.tap()
        let change = button("Turns & swaps")
        XCTAssertTrue(change.waitForExistence(timeout: 5), "Turns & swaps is in the menu")

        // Ask Sara (turn 1) to swap: a short confirmation of both turns.
        change.tap()
        let request = button("Request swap for round 1")
        XCTAssertTrue(request.waitForExistence(timeout: 10), "occupied turn offers Request swap")
        shot("Choose turn with Request swap")
        request.tap()
        XCTAssertTrue(app.staticTexts["Ask Sara to swap?"].waitForExistence(timeout: 5))
        XCTAssertTrue(label(containing: "Nothing changes until Sara accepts").exists, "both turns explained before confirming")
        shot("Swap request confirmation")
        button("Send swap request").tap()
        let asked = allowNotificationsIfAsked()
        if !asked { XCTAssertTrue(label(containing: "Swap request sent").waitForExistence(timeout: 10)) }
        let cancel = button("Cancel swap request for round 1")
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "pending request shown on the turn")
        shot("Swap requested")

        // Sender cancels: both turns stay.
        cancel.tap()
        app.alerts.buttons["Cancel request"].tap()
        XCTAssertTrue(label(containing: "Swap request cancelled").waitForExistence(timeout: 10))
        XCTAssertTrue(request.waitForExistence(timeout: 10), "can ask again after cancelling")

        // Incoming: Huda asked for Fatima's turn 3 (seeded). It's on this same screen
        // (not in the room). Accept → Fatima has turn 2.
        let incoming = label(containing: "Huda wants to swap")
        guard incoming.waitForExistence(timeout: 10) else {
            throw XCTSkip("Huda's seeded request was already answered in an earlier run.")
        }
        XCTAssertTrue(button("Accept").waitForExistence(timeout: 10), "Accept on the compact card")
        XCTAssertTrue(label(containing: "→").exists, "both turns shown on the card")
        shot("Incoming swap request card")
        button("Accept").tap()
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS 'instead of round'")).firstMatch
            .waitForExistence(timeout: 5), "says what changes before accepting")
        app.alerts.buttons["Swap"].tap()
        sleep(2)
        XCTAssertTrue(label(containing: "Your turn").waitForExistence(timeout: 10), "turns exchanged")
        XCTAssertFalse(incoming.exists, "request resolved")
        shot("After accepting the swap")
    }

    // MARK: 3 · Local device notification while the app runs

    func test3_NewInvitationShowsDeviceNotificationAndOpensIt() throws {
        app.launchArguments.append("-BenahDemoLiveInvite")
        launchToHome()
        // Sara invites Fatima ~15 s after launch (demo only).
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "New Jam'iya invitation")).firstMatch
        guard banner.waitForExistence(timeout: 40) else {
            throw XCTSkip("No banner: notifications not allowed on this simulator (run test2 first).")
        }
        XCTAssertFalse(banner.label.contains("BHD"), "no amounts in the notification")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Local notification banner"
        attachment.lifetime = .keepAlways
        add(attachment)
        banner.tap()
        XCTAssertTrue(button("Accept invitation").waitForExistence(timeout: 15), "tapping opens the invitation")
        XCTAssertTrue(label(containing: "Book Club").exists)
        shot("Invitation opened from the notification")
    }
}
