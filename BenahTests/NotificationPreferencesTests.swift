// NotificationPreferencesTests.swift
// The notification switches in Profile → Preferences: "All notifications" and each topic.

import XCTest
@testable import Benah

final class NotificationPreferencesTests: XCTestCase {
    private func user() -> AppUser { AppUser(id: "u", firstName: "Omar", surname: "X", phone: "39000000") }

    func testAllOnByDefault() {
        let person = user()
        XCTAssertTrue(person.allNotificationsOn)
        XCTAssertTrue(NotificationTopic.allCases.allSatisfy { person.wantsNotifications(about: $0) })
    }

    func testAllOffThenOneTopicOnByItself() {
        var person = user()
        person.setOffTopics(Set(NotificationTopic.allCases.map(\.rawValue)))
        XCTAssertFalse(person.notificationsEnabled)
        XCTAssertFalse(person.allNotificationsOn)

        var off = person.offTopics
        off.remove(NotificationTopic.swapRequests.rawValue)
        person.setOffTopics(off)

        XCTAssertTrue(person.wantsNotifications(about: .swapRequests))
        XCTAssertFalse(person.wantsNotifications(about: .paymentReminders))
        XCTAssertFalse(person.allNotificationsOn, "only one is on, so All notifications is not")
    }

    func testAnOlderAccountWithAllNotificationsOffCountsAsAllTopicsOff() {
        var person = user()
        person.notificationsEnabled = false
        XCTAssertEqual(person.offTopics.count, NotificationTopic.allCases.count)
    }

    func testAllOnAgain() {
        var person = user()
        person.setOffTopics(Set(NotificationTopic.allCases.map(\.rawValue)))
        person.setOffTopics([])
        XCTAssertTrue(person.allNotificationsOn)
        XCTAssertTrue(person.notificationsEnabled)
    }

    func testTurningOneTopicOffKeepsTheRestOn() {
        var person = user()
        person.setOffTopics([NotificationTopic.invitations.rawValue])
        XCTAssertFalse(person.wantsNotifications(about: .invitations))
        XCTAssertTrue(person.wantsNotifications(about: .paymentReminders))
        XCTAssertFalse(person.allNotificationsOn)
    }
}
