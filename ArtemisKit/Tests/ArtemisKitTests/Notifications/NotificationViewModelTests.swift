import Common
import UserStore
import XCTest
@testable import Notifications

/// The notification list offers the push notification setup as long as the user session says that it was skipped.
@MainActor
final class NotificationViewModelTests: XCTestCase {
    private let session = UserSessionFactory.shared

    override func tearDown() async throws {
        session.saveNotificationDeviceConfiguration(token: nil, encryptionKey: nil, skippedNotifications: true)
    }

    func testSkippedStatusFollowsTheUserSession() async {
        session.saveNotificationDeviceConfiguration(token: nil, encryptionKey: nil, skippedNotifications: true)
        let model = NotificationViewModel(courseId: 1)
        XCTAssertTrue(model.skippedNotifications)

        session.saveNotificationDeviceConfiguration(token: "token", encryptionKey: nil, skippedNotifications: false)
        await waitUntil("skipped status is cleared") { [model] in !model.skippedNotifications }

        session.saveNotificationDeviceConfiguration(token: nil, encryptionKey: nil, skippedNotifications: true)
        await waitUntil("skipped status is set again") { [model] in model.skippedNotifications }
    }
}
