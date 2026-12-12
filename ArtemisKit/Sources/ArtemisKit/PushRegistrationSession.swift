import Common
import UserStore

/// The parts of the login session that `AppDelegate` changes when the device token request fails.
///
/// `UserSession` cannot be created or subclassed outside the core modules, so this is what lets tests check the
/// failure handling with a session of their own.
protocol PushRegistrationSession: AnyObject {
    var notificationSetupError: UserFacingError? { get set }

    func saveNotificationDeviceConfiguration(token: String?, encryptionKey: String?, skippedNotifications: Bool)
}

extension UserSession: PushRegistrationSession {}
