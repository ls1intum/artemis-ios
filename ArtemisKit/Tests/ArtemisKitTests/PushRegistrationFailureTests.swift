import Common
import UIKit
import XCTest
@testable import ArtemisKit

/// A failed device token request used to be stored as if the user had skipped push notifications: nothing asked for a
/// token again, and the key of the registration the server still used was gone, so every push showed only the generic
/// text. The failure is now reported and the configuration kept.
@MainActor
final class PushRegistrationFailureTests: XCTestCase {

    private final class SessionStub: PushRegistrationSession {
        var notificationSetupError: UserFacingError?
        private(set) var savedConfigurations = 0

        func saveNotificationDeviceConfiguration(token: String?, encryptionKey: String?, skippedNotifications: Bool) {
            savedConfigurations += 1
        }
    }

    private struct TokenRequestFailure: LocalizedError {
        var errorDescription: String? {
            "No connection to the push service"
        }
    }

    func testFailedTokenRequestKeepsTheConfiguration() {
        let session = SessionStub()
        let delegate = AppDelegate()
        delegate.pushRegistrationSession = session

        delegate.application(UIApplication.shared, didFailToRegisterForRemoteNotificationsWithError: TokenRequestFailure())

        XCTAssertEqual(session.savedConfigurations, 0, "A failed request is not the user's opt-out")
    }

    func testFailedTokenRequestIsReported() {
        let session = SessionStub()
        let delegate = AppDelegate()
        delegate.pushRegistrationSession = session

        delegate.application(UIApplication.shared, didFailToRegisterForRemoteNotificationsWithError: TokenRequestFailure())

        XCTAssertEqual(session.notificationSetupError?.title,
                       "Push notifications could not be set up. Try again or choose Skip.",
                       "The user sees our message, not the system's description of the error")
    }
}
