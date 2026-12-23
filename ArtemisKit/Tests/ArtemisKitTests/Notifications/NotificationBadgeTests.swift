import UserNotifications
import XCTest
@testable import Notifications

/// The app badge counts the message notifications in Notification Center. Nothing set it before, so it stayed at
/// zero while unread messages waited there.
final class NotificationBadgeTests: XCTestCase {

    func testUpdateCountsOnlyMessageNotifications() async {
        let notifications = BadgeRecordingNotifications(delivered: [
            BadgeRecordingNotifications.message("a"),
            BadgeRecordingNotifications.other("reminder"),
            BadgeRecordingNotifications.message("b", channelId: 8)
        ])

        await NotificationBadge(notifications: notifications).update()

        XCTAssertEqual(notifications.setBadges, [2])
    }

    func testRemoveCountsWhatRemainsWithoutTheRemovedOnesStillListed() async {
        let notifications = BadgeRecordingNotifications(delivered: [
            BadgeRecordingNotifications.message("a"),
            BadgeRecordingNotifications.message("b"),
            BadgeRecordingNotifications.message("c", channelId: 8),
            BadgeRecordingNotifications.other("reminder")
        ], keepsRemovedListed: true)

        await NotificationBadge(notifications: notifications).remove(["a", "b"])

        XCTAssertEqual(notifications.removed, ["a", "b"])
        XCTAssertEqual(notifications.setBadges, [1])
    }

    func testNewMessageNotificationCountsItselfOnTopOfTheDeliveredOnes() async throws {
        let notifications = BadgeRecordingNotifications(delivered: [
            BadgeRecordingNotifications.message("a"),
            BadgeRecordingNotifications.message("b", channelId: 8),
            BadgeRecordingNotifications.other("reminder")
        ])
        let content = try XCTUnwrap(BadgeRecordingNotifications.message("new").content.mutableCopy() as? UNMutableNotificationContent)

        await NotificationBadge(notifications: notifications).setBadge(of: content, identifier: "new")

        XCTAssertEqual(content.badge, 3)
    }

    func testNotificationThatReplacesADeliveredOneCountsOnce() async throws {
        let notifications = BadgeRecordingNotifications(delivered: [
            BadgeRecordingNotifications.message("a"),
            BadgeRecordingNotifications.message("b")
        ])
        let content = try XCTUnwrap(BadgeRecordingNotifications.message("a").content.mutableCopy() as? UNMutableNotificationContent)

        await NotificationBadge(notifications: notifications).setBadge(of: content, identifier: "a")

        XCTAssertEqual(content.badge, 2)
    }

    func testNotificationThatTakesThePlaceOfAnotherCountsOnce() async throws {
        let notifications = BadgeRecordingNotifications(delivered: [
            BadgeRecordingNotifications.message("mention"),
            BadgeRecordingNotifications.message("b")
        ], keepsRemovedListed: true)
        let content = try XCTUnwrap(BadgeRecordingNotifications.message("new").content.mutableCopy() as? UNMutableNotificationContent)

        await NotificationBadge(notifications: notifications).setBadge(of: content, identifier: "new", replacing: ["mention"])

        XCTAssertEqual(content.badge, 2)
    }

    func testRemovesOnlyCourseUpdatesThatArePastDue() async {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        let notifications = BadgeRecordingNotifications(delivered: [
            BadgeRecordingNotifications.courseUpdate("past", dueDate: now.addingTimeInterval(-1)),
            BadgeRecordingNotifications.courseUpdate("future", dueDate: now.addingTimeInterval(1)),
            BadgeRecordingNotifications.courseUpdate("without"),
            BadgeRecordingNotifications.message("message"),
            BadgeRecordingNotifications.other("reminder")
        ])

        await NotificationBadge(notifications: notifications).removePastDue(at: now)

        XCTAssertEqual(notifications.removed, ["past"])
        XCTAssertTrue(notifications.setBadges.isEmpty)
    }

    func testOtherNotificationKeepsItsBadge() async throws {
        let notifications = BadgeRecordingNotifications(delivered: [BadgeRecordingNotifications.message("a")])
        let content = try XCTUnwrap(BadgeRecordingNotifications.other("reminder").content.mutableCopy() as? UNMutableNotificationContent)

        await NotificationBadge(notifications: notifications).setBadge(of: content, identifier: "reminder")

        XCTAssertNil(content.badge)
    }
}
