//
//  RootSessionState.swift
//  ArtemisKit
//

import Common
import SharedModels
import UserStore

/// The part of `UserSession` that `RootViewModel` reads and writes.
///
/// `UserSession` cannot be created outside the core modules, so tests control the login state through this protocol.
/// Conforming types are observable with Observation, because `RootViewModel` follows the session with `Observations`.
protocol RootSessionState: AnyObject {
    var isLoggedIn: Bool { get }
    var user: User? { get set }
    var notificationSetupError: UserFacingError? { get set }

    func setTokenExpired(expired: Bool)
    func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration?
}

extension UserSession: RootSessionState {}
