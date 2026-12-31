// ManualFixesUITests.swift
// Taps through the real screens on the LOCAL Firebase emulators (demo mode, see
// EmulatorSupport.seedDemoIfRequested): never the real project, SMS or data.
//
// Run with the emulators up (see BENAH_PROJECT.md). Light/dark: set the simulator's
// appearance first (xcrun simctl ui booted appearance dark). Contacts states: the tests
// reset the permission themselves where they need "not asked yet"; limited access is set with
// xcrun simctl privacy booted grant contacts-limited com.benah.app.
// Screenshots are attached to the test results (xcresult).

import XCTest

final class ManualFixesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-BenahEmulatorDemo", "-permissionsAsked", "YES"]
    }

    // MARK: Helpers

    /// Launches demo mode and waits for Home. The very first launch can land on the name step
    /// (the demo account signs in a moment before its profile is saved): launch again then.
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

    private func label(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Bahrain calendar, like the app (the test never hardcodes today).
    private var bahrain: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Bahrain")!
        return c
    }

    private func monthName(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = bahrain.timeZone
        f.dateFormat = "MMMM"
        return f.string(from: date)
    }

    /// The calendar's button for a day, e.g. "Today, Thursday, 10 December".
    private func dayButton(_ date: Date) -> XCUIElement {
        let text = "\(bahrain.component(.day, from: date)) \(monthName(date))"
        return app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", ", " + text)).firstMatch
    }

    /// The Jam'iyas I'm in running under Activity → "See all" (label of each row), then back to
    /// Home. An unanswered invitation is there too, under "Needs you" with its "Invitation" tag: not counted.
    private func inProgressJamiyas() -> [String] {
        // Each part of Home has its own "See all": the one beside "Activity".
        let heading = app.staticTexts["Activity"]
        XCTAssertTrue(heading.waitForExistence(timeout: 10))
        let seeAll = app.buttons.matching(NSPredicate(format: "label == %@", "See all")).allElementsBoundByIndex
            .first { abs($0.frame.midY - heading.frame.midY) < 20 }
        XCTAssertNotNil(seeAll)
        seeAll?.tap()
        XCTAssertTrue(app.staticTexts["In progress"].waitForExistence(timeout: 10), "See all lists what's running")
        // Only a Jam'iya's row says its amount "a month".
        let rows = app.buttons.matching(NSPredicate(format: "value CONTAINS %@ AND NOT label CONTAINS %@", " a month", "Invitation"))
        // Finished groups are below, under "Completed".
        let completed = app.staticTexts["Completed"]
        let end = completed.exists ? completed.frame.minY : .infinity
        let names = rows.allElementsBoundByIndex.filter { $0.frame.minY < end }.map(\.label)
        shot("See all")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Hello, Fatima"].waitForExistence(timeout: 10))
        return names
    }

    private func openJamiyaTab() {
        let tabs = app.buttons.matching(NSPredicate(format: "label == %@", "Jam'iya"))
        XCTAssertTrue(tabs.firstMatch.waitForExistence(timeout: 10))
        tabs.element(boundBy: tabs.count - 1).tap() // the tab bar is the last match
    }

    /// Jam'iya tab → + → name → amount → the start date step.
    private func goToStartDateStep(name: String) {
        openJamiyaTab()
        // The + is a menu now: Create a Jam'iya · Join with a code.
        let plus = button("Create or join a Jam'iya")
        XCTAssertTrue(plus.waitForExistence(timeout: 10))
        plus.tap()
        let create = button("Create a Jam'iya")
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        create.tap()
    }

    private func fillBasicsAndAmount(name: String) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        // Right after an iOS permission screen closes, the first tap may not focus the field.
        for _ in 0..<5 {
            field.tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: 2) { break }
        }
        field.typeText(name)
        button("Next").tap()
        XCTAssertTrue(button("Continue").waitForExistence(timeout: 5))
        button("Continue").tap() // default amount (BHD 50) is valid
    }

    // MARK: 1 · Calendar + 2/3 · invite step with full contacts access

    func testCalendarOpensOnTodayAndInviteStepHasNoPermissionCard() {
        launchToHome()
        goToStartDateStep(name: "Calendar check")
        fillBasicsAndAmount(name: "Calendar check")

        // Step 3: the current month, today picked, earlier days off.
        let today = Date()
        let year = bahrain.component(.year, from: today)
        XCTAssertTrue(label(containing: "\(monthName(today)) \(year)").waitForExistence(timeout: 5),
                      "calendar opens on \(monthName(today)) \(year), not next month")
        let todayButton = dayButton(today)
        XCTAssertTrue(todayButton.exists, "today is shown")
        XCTAssertTrue(todayButton.label.hasPrefix("Today"), "iOS marks the same day as today")
        XCTAssertTrue(todayButton.isSelected, "today is the default start date")
        let dayNumber = bahrain.component(.day, from: today)
        XCTAssertTrue(label(containing: "on day \(dayNumber) of each month").exists)
        if dayNumber > 1 {
            let yesterday = bahrain.date(byAdding: .day, value: -1, to: today)!
            XCTAssertFalse(dayButton(yesterday).isEnabled, "past days can't be picked")
        }
        shot("Step 3 calendar (today)")

        // Pick a later day this month: the schedule line follows it.
        let later = bahrain.date(byAdding: .day, value: 3, to: today)!
        if bahrain.component(.month, from: later) == bahrain.component(.month, from: today) {
            dayButton(later).tap()
            let laterDay = bahrain.component(.day, from: later)
            XCTAssertTrue(label(containing: "on day \(laterDay) of each month").waitForExistence(timeout: 3),
                          "schedule line updates to the picked day")
            shot("Step 3 calendar (later day picked)")
        }

        // Step 4: original design, no big permission card; Benah contacts listed.
        button("Continue").tap()
        XCTAssertTrue(app.staticTexts["Invite members"].waitForExistence(timeout: 5))
        XCTAssertFalse(label(containing: "Invite from your contacts").exists, "no permission card on top")
        XCTAssertFalse(label(containing: "Allow access to contacts").exists)
        XCTAssertTrue(app.textFields["Search contacts"].exists || label(containing: "Search name or number").exists)
        XCTAssertTrue(label(containing: "Kate Bell").waitForExistence(timeout: 15), "contacts listed")
        XCTAssertTrue(label(containing: "Anna Haro").exists)
        shot("Step 4 invite (full access)")
    }

    // MARK: 2 · Not asked yet → asked on Create; declining still lets you create

    func testContactsAskedOnCreateAndDecliningStillCreates() {
        app.resetAuthorizationStatus(for: .contacts) // "not asked yet"
        launchToHome()
        goToStartDateStep(name: "Declined contacts")

        // The native iOS prompt appears as soon as Create is pressed: decline it.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let dontAllow = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        XCTAssertTrue(dontAllow.waitForExistence(timeout: 10), "contacts prompt shown on Create")
        shot("Contacts prompt on Create")
        dontAllow.tap()

        fillBasicsAndAmount(name: "Declined contacts")
        button("Continue").tap()
        XCTAssertTrue(app.staticTexts["Invite members"].waitForExistence(timeout: 5))
        XCTAssertTrue(label(containing: "Contacts are off").exists, "one quiet line, not a card")
        XCTAssertFalse(label(containing: "Invite from your contacts").exists)
        shot("Step 4 invite (contacts declined)")

        // Still creates; the join code is how people are invited.
        button("Create Jam'iya").tap()
        // Terms: one card per point, "Got it, next" until the last one.
        let next = button("Got it, next")
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        while next.exists { next.tap() }
        let agree = button("Agree and create")
        XCTAssertTrue(agree.waitForExistence(timeout: 10))
        agree.tap()
        XCTAssertTrue(label(containing: "Share the join code").waitForExistence(timeout: 15)
                      || label(containing: "J-").waitForExistence(timeout: 5), "created with a join code")
        shot("Created without contacts")
    }

    // MARK: 3 · Limited access: pick some contacts in iOS's own flow, add more later

    /// Finds a button or cell in the app or in iOS's own (out-of-process) contact screens.
    private func systemElement(_ label: String) -> XCUIElement? {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for root in [springboard, app!] {
            for query in [root.cells, root.buttons] {
                let e = query.matching(NSPredicate(format: "label == %@", label)).firstMatch
                if e.exists { return e }
            }
        }
        return nil
    }

    private func waitForSystemElement(_ label: String, timeout: TimeInterval = 10) -> XCUIElement? {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if let e = systemElement(label), e.isHittable { return e }
            usleep(300_000)
        }
        return nil
    }

    func testLimitedAccessOffersAddMore() throws {
        app.resetAuthorizationStatus(for: .contacts)
        launchToHome()
        goToStartDateStep(name: "Limited contacts")

        // iOS: Continue → Select Contacts → tick only Kate Bell → Continue.
        let cont = try XCTUnwrap(waitForSystemElement("Continue"))
        cont.tap()
        try XCTUnwrap(waitForSystemElement("Select Contacts")).tap()
        try XCTUnwrap(waitForSystemElement("Kate Bell"), "iOS contact picker").tap()
        shot("iOS: only Kate Bell selected")
        try XCTUnwrap(waitForSystemElement("Continue")).tap()
        try XCTUnwrap(waitForSystemElement("Allow Selected Contact"), "iOS confirms the selection").tap()

        fillBasicsAndAmount(name: "Limited contacts")
        button("Continue").tap()
        XCTAssertTrue(app.staticTexts["Invite members"].waitForExistence(timeout: 5))
        XCTAssertTrue(label(containing: "sharing some contacts").waitForExistence(timeout: 5), "limited state shown")
        XCTAssertTrue(button("Add more").exists)
        XCTAssertTrue(button("Manage shared contacts or allow all in Settings").exists
                      || button("Settings").exists, "manage / full access option")
        XCTAssertTrue(label(containing: "Kate Bell").waitForExistence(timeout: 10), "the shared contact is listed")
        XCTAssertFalse(label(containing: "Anna Haro").exists, "contacts not shared aren't listed")
        shot("Step 4 invite (limited: Kate only)")

        // Add more: iOS's picker; share Anna Haro (on Benah) and she appears right away.
        button("Add more").tap()
        let anna = try XCTUnwrap(waitForSystemElement("Anna Haro", timeout: 15), "add-more picker")
        shot("iOS: add more contacts")
        anna.tap()
        for done in ["Continue", "Done", "Add"] {
            if let e = systemElement(done), e.isHittable { e.tap(); break }
        }
        for confirm in ["Allow Selected Contact", "Allow Selected Contacts"] {
            if let e = waitForSystemElement(confirm, timeout: 3) { e.tap(); break }
        }
        XCTAssertTrue(label(containing: "Anna Haro").waitForExistence(timeout: 15),
                      "newly shared Benah contact appears without restarting")
        XCTAssertTrue(label(containing: "Kate Bell").exists)
        let kateRows = app.staticTexts.matching(NSPredicate(format: "label == 'Kate Bell'")).count
        XCTAssertEqual(kateRows, 1, "no duplicate rows after the refresh")
        shot("Step 4 invite (limited: Kate + Anna)")
    }

    // MARK: 4 · Invitation from the envelope on Home → accept → In progress

    func testInvitationOnHomeCanBeAcceptedAndMovesToInProgress() throws {
        launchToHome()
        // The envelope in the header says how many invitations are waiting.
        let envelope = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Invitations")).firstMatch
        XCTAssertTrue(envelope.waitForExistence(timeout: 10))
        guard envelope.label.contains("waiting") else {
            throw XCTSkip("No pending invitation (already accepted in an earlier run).")
        }
        let before = inProgressJamiyas()
        XCTAssertFalse(before.contains { $0.contains("Family Jam'iya") }, "an invitation isn't in progress yet")
        shot("Home with invitation")

        envelope.tap()
        XCTAssertTrue(label(containing: "Family Jam'iya").waitForExistence(timeout: 10), "the sheet lists the invitation")
        XCTAssertTrue(label(containing: "Hosted by Huda Ali").exists)
        shot("Invitations sheet")
        button("Accept").tap()
        // Terms: one card per point, "Got it, next" until the last one.
        let next = button("Got it, next")
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        while next.exists { next.tap() }
        let agree = button("Agree and join")
        XCTAssertTrue(agree.waitForExistence(timeout: 10))
        agree.tap()
        sleep(2)

        app.swipeDown(velocity: .fast) // close the sheet
        XCTAssertTrue(app.staticTexts["Hello, Fatima"].waitForExistence(timeout: 10))
        let noneWaiting = NSPredicate(format: "label == 'Invitations'")
        expectation(for: NSPredicate(format: "exists == true"),
                    evaluatedWith: app.buttons.matching(noneWaiting).firstMatch)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(label(containing: "Family Jam'iya").exists, "listed on Home")
        let after = inProgressJamiyas()
        XCTAssertEqual(after.count, before.count + 1, "accepted: now counted in progress")
        XCTAssertTrue(after.contains { $0.contains("Family Jam'iya") }, "accepted: listed with the running ones")
        shot("Home after accepting")
    }
}
