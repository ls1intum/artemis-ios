import Common
import Foundation
import SharedModels
import UserStore

/// The parts of the login session that `RootViewModel` reads and changes.
///
/// `UserSession` cannot be created or subclassed outside the core modules, so this is what lets tests check the
/// reaction to a logout with a session of their own.
protocol RootViewModelSession: AnyObject {
    var isLoggedIn: Bool { get }
    var sessionID: UUID? { get }
    var user: Account? { get set }
    var notificationSetupError: UserFacingError? { get set }

    func setTokenExpired(expired: Bool)
    func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration?
}

extension UserSession: RootViewModelSession {}
