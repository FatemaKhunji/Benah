// AppIconBadgeTests.swift
// The number on the app icon follows the bell.

import XCTest
@testable import Benah

@MainActor
final class AppIconBadgeTests: XCTestCase {
    func testTheIconFollowsTheBellAndIsClearedOnSignOut() {
        let original = AppIconBadge.show
        defer { AppIconBadge.clear(); AppIconBadge.show = original }
        var shown: [Int] = []
        AppIconBadge.show = { shown.append($0) }
        AppIconBadge.clear()
        XCTAssertEqual(shown, [0])

        AppIconBadge.refresh()
        XCTAssertEqual(shown, [0], "not counted yet: the icon is left as it is")

        AppIconBadge.set(3)
        AppIconBadge.set(3)
        XCTAssertEqual(shown, [0, 3], "the same number isn't sent twice")
        AppIconBadge.refresh()
        XCTAssertEqual(shown, [0, 3, 3], "notifications were just allowed: shown again")

        AppIconBadge.set(0)
        AppIconBadge.clear()
        AppIconBadge.refresh()
        XCTAssertEqual(shown, [0, 3, 3, 0, 0], "signed out: the old number never comes back")
    }
}
