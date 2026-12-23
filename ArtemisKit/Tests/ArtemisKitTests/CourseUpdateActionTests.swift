import Notifications
import PushNotifications
import UserNotifications
import XCTest
@testable import ArtemisKit
@testable import Messages

/// The notification of a course update offers to open its course and to be marked as read. The app ignored both, because
/// it only handled the actions of messages.
@MainActor
final class CourseUpdateActionTests: XCTestCase {

    func testOpenCourseOpensTheCourseAndATapOpensTheUpdate() {
        let request = BadgeRecordingNotifications.courseUpdate("update")

        XCTAssertEqual(AppDelegate.targetURL(of: request, actionIdentifier: PushNotificationActionIdentifiers.openCourse), "courses/3")
        XCTAssertEqual(AppDelegate.targetURL(of: request, actionIdentifier: UNNotificationDefaultActionIdentifier), "courses/3/exercises/5")
    }

    func testMarkAsReadRemovesOnlyItsNotification() async throws {
        let request = BadgeRecordingNotifications.courseUpdate("update")
        let notifications = BadgeRecordingNotifications(delivered: [
            request,
            BadgeRecordingNotifications.courseUpdate("other"),
            BadgeRecordingNotifications.message("message")
        ])
        let delegate = AppDelegate()
        delegate.notificationBadge = NotificationBadge(notifications: notifications)
        let sessionID = UUID()

        let markAsRead = delegate.courseUpdateAction(for: request,
                                                     actionIdentifier: PushNotificationActionIdentifiers.markAsRead,
                                                     sessionID: sessionID)
        let action = try XCTUnwrap(markAsRead)
        _ = await action.perform()

        XCTAssertEqual(action.session.sessionID, sessionID)
        XCTAssertEqual(notifications.removed, ["update"])
        XCTAssertEqual(notifications.setBadges, [1])
    }

    func testOtherResponsesOpenTheirLink() {
        let delegate = AppDelegate()
        let update = BadgeRecordingNotifications.courseUpdate("update")
        let reminder = BadgeRecordingNotifications.other("reminder")

        XCTAssertNil(delegate.courseUpdateAction(for: update, actionIdentifier: UNNotificationDefaultActionIdentifier, sessionID: UUID()))
        XCTAssertNil(delegate.courseUpdateAction(for: update, actionIdentifier: PushNotificationActionIdentifiers.openCourse, sessionID: UUID()))
        XCTAssertNil(delegate.courseUpdateAction(for: reminder, actionIdentifier: PushNotificationActionIdentifiers.markAsRead, sessionID: UUID()))
    }
}
