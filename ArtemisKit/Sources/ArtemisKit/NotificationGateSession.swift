import Foundation
import PushNotifications
import UserStore

/// The parts of the login session that decide whether a notification may still act. A protocol, so that tests check
/// notifications against a session of their own instead of the shared, Keychain-backed one.
protocol NotificationGateSession: AnyObject {
    var sessionID: UUID? { get }

    func performIfCurrent<T>(_ sessionID: UUID?, _ body: () throws -> T) rethrows -> T?
    func belongsToCurrentSession(userInfo: [AnyHashable: Any]) -> Bool
    func setTokenExpired(expired: Bool)
    func endSession(ifCurrent sessionID: UUID) -> Bool
}

extension UserSession: NotificationGateSession {
    func belongsToCurrentSession(userInfo: [AnyHashable: Any]) -> Bool {
        PushNotificationResponseHandler.belongsToCurrentSession(userInfo: userInfo)
    }
}
