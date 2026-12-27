import Notifications
import UIKit
import XCTest
@testable import ArtemisKit

/// Leaving the app used to set the badge to zero, although the messages it counts were still unread.
@MainActor
final class AppDelegateBadgeTests: XCTestCase {

    func testEnteringTheBackgroundCountsTheMessageNotificationsLeft() async {
        let notifications = BadgeRecordingNotifications(delivered: [
            BadgeRecordingNotifications.message("a"),
            BadgeRecordingNotifications.message("b", channelId: 8),
            BadgeRecordingNotifications.other("reminder")
        ])
        let delegate = AppDelegate()
        delegate.notificationBadge = NotificationBadge(notifications: notifications)
        delegate.continueQueuedMessageSendingInBackground = {}

        delegate.applicationDidEnterBackground(UIApplication.shared)

        await waitForBadge(of: notifications)
        XCTAssertEqual(notifications.setBadges, [2])
    }

    func testRemovingANotificationOfAnEndedSessionCountsTheOthers() async {
        let notifications = BadgeRecordingNotifications(delivered: [
            BadgeRecordingNotifications.message("a"),
            BadgeRecordingNotifications.message("b")
        ])
        let delegate = AppDelegate()
        delegate.notificationBadge = NotificationBadge(notifications: notifications)

        delegate.removeDeliveredNotifications(["a"])

        await waitForBadge(of: notifications)
        XCTAssertEqual(notifications.setBadges, [1])
        XCTAssertEqual(notifications.removed, ["a"])
    }

    /// Waits for the badge that the delegate sets in a task of its own. A bound keeps a missing badge from hanging the suite.
    private func waitForBadge(of notifications: BadgeRecordingNotifications) async {
        let badgeSet = expectation(description: "The badge is set")
        let waiter = Task {
            for await _ in notifications.badges {
                badgeSet.fulfill()
                return
            }
        }
        await fulfillment(of: [badgeSet], timeout: 5)
        waiter.cancel()
    }
}
