// NotificationPreferencesTests.swift
// The notification switches in Profile → Preferences: "All notifications" and each topic.

import XCTest
@testable import Benah

final class NotificationPreferencesTests: XCTestCase {
    private func user() -> AppUser { AppUser(id: "u", firstName: "Omar", surname: "X", phone: "39000000") }

    private func isAllOn(_ person: AppUser) -> Bool {
        NotificationTopic.allCases.allSatisfy { person.wantsNotifications(about: $0) }
    }

    func testAllOnByDefault() {
        XCTAssertTrue(isAllOn(user()))
    }

    func testAllOffThenOnTurnsEverySwitchOn() {
        var person = self.person(off: .jamiyaReminders, .qattahUpdates, .monthlyLimit)
        person.setAllNotifications(false)
        XCTAssertTrue(NotificationTopic.allCases.allSatisfy { !person.wantsNotifications(about: $0) })

        person.setAllNotifications(true)
        XCTAssertTrue(isAllOn(person))
    }

    func testAnOlderAccountWithEveryTopicOffGetsEverythingWhenTurnedOn() {
        let before = ["paymentReminders", "invitations", "lammahUpdates", "swapRequests", "collectionUpdates"]
        for saved in [before, NotificationTopic.allCases.map(\.rawValue)] {
            var person = user()
            person.notificationsEnabled = false
            person.disabledNotificationTopics = saved
            person.setAllNotifications(true)
            XCTAssertTrue(isAllOn(person))
        }
    }

    func testTurningOneTopicOffKeepsTheRestOn() {
        var person = user()
        person.setTopic(.qattahInvitations, on: false)
        XCTAssertFalse(person.wantsNotifications(about: .qattahInvitations))
        XCTAssertTrue(person.wantsNotifications(about: .jamiyaReminders))
    }

    // MARK: Which switches a notification listens to

    private func note(_ kind: AppNotification.Kind, _ module: Module?, event: JamiyaEvent? = nil,
                      reference: String? = nil) -> AppNotification {
        AppNotification(id: "n", kind: kind, module: module, title: "t", body: "", groupId: "g",
                        referenceId: reference, event: event?.rawValue)
    }
    private func person(off topics: NotificationTopic...) -> AppUser {
        var person = user()
        for topic in topics { person.setTopic(topic, on: false) }
        return person
    }

    func testAGroupSwitchTurnsOffEverythingFromThatKindOfGroup() {
        let noJamiya = person(off: .jamiyaUpdates)
        for item in [note(.invitation, .jamiya), note(.swapRequest, .jamiya), note(.general, .jamiya, event: .started)] {
            XCTAssertFalse(noJamiya.wantsNotification(item))
        }
        XCTAssertTrue(noJamiya.wantsNotification(note(.reminder, .qattah)))

        let noQattah = person(off: .qattahUpdates)
        for kind in [AppNotification.Kind.paymentDue, .paymentReceived, .reminder, .general, .invitation] {
            XCTAssertFalse(noQattah.wantsNotification(note(kind, .qattah)))
        }
        XCTAssertTrue(noQattah.wantsNotification(note(.invitation, .lammah)))
        XCTAssertFalse(person(off: .lammahUpdates).wantsNotification(note(.reminder, .lammah)))
    }

    func testATypeSwitchTurnsOffOnlyThatTypeInThatGroup() {
        let noReminders = person(off: .jamiyaReminders)
        XCTAssertFalse(noReminders.wantsNotification(note(.reminder, .jamiya, event: .paymentLate)))
        XCTAssertTrue(noReminders.wantsNotification(note(.reminder, .jamiya, event: .debt)), "news, not a reminder")
        XCTAssertTrue(noReminders.wantsNotification(note(.reminder, .qattah)))
        XCTAssertFalse(person(off: .qattahReminders).wantsNotification(note(.reminder, .qattah)))
        XCTAssertFalse(person(off: .lammahReminders).wantsNotification(note(.reminder, .lammah)))

        XCTAssertFalse(person(off: .lammahInvitations).wantsNotification(note(.invitation, .lammah)))
        XCTAssertTrue(person(off: .lammahInvitations).wantsNotification(note(.invitation, .jamiya)))
        XCTAssertFalse(person(off: .swapRequests).wantsNotification(note(.swapAccepted, .jamiya)))
        XCTAssertFalse(person(off: .collectionUpdates).wantsNotification(note(.paymentReceived, .qattah)))
        XCTAssertTrue(person(off: .collectionUpdates).wantsNotification(note(.paymentReceived, .jamiya, event: .paymentConfirmed)))
    }

    func testAChoiceSavedBeforeCountsForEveryGroup() {
        var person = user()
        person.disabledNotificationTopics = ["paymentReminders"]
        XCTAssertFalse(person.wantsNotifications(about: .jamiyaReminders))
        XCTAssertFalse(person.wantsNotifications(about: .qattahReminders))

        person.setTopic(.qattahReminders, on: true)
        XCTAssertTrue(person.wantsNotifications(about: .qattahReminders))
        XCTAssertFalse(person.wantsNotifications(about: .jamiyaReminders), "still off")
    }

    func testTheMainSwitchesStayOnWhenOneTypeIsOff() {
        for group in NotificationTopic.groups {
            for type in group.types {
                let person = self.person(off: type)
                XCTAssertTrue(person.notificationsEnabled)
                XCTAssertTrue(person.wantsNotifications(about: group), "\(type)")
            }
        }
    }

    func testAGroupOffThenOnTurnsAllItsTypesOnAndNoOthers() {
        for group in NotificationTopic.groups {
            var person = self.person(off: .monthlyLimit)
            for type in group.types { person.setTopic(type, on: false) }
            person.setTopic(group, on: false)
            person.setTopic(group, on: true)
            XCTAssertEqual(person.offTopics, [NotificationTopic.monthlyLimit.rawValue])
        }
    }

    func testTheBenahTeamIsOnlyTurnedOffWithAllNotifications() {
        let message = note(.general, .jamiya, reference: AdminService.adminMessageReference)
        XCTAssertTrue(person(off: .jamiyaUpdates).wantsNotification(message))
        var off = user()
        off.setAllNotifications(false)
        XCTAssertFalse(off.wantsNotification(message))
    }

    func testEverySwitchIsShown() {
        let shown = NotificationTopic.groups + NotificationTopic.groups.flatMap(\.types) + [.monthlyLimit]
        XCTAssertEqual(shown.count, NotificationTopic.allCases.count)
        XCTAssertEqual(Set(shown), Set(NotificationTopic.allCases))
    }
}
