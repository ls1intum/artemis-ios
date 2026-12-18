//
//  DeliveredNotifications.swift
//  ArtemisKit
//

import UserNotifications

/// The notifications in Notification Center that a notification action changes, and the app icon badge that counts
/// them. Tests use their own list instead of the system's notification center.
public protocol DeliveredNotifications: Sendable {
    func deliveredRequests() async -> [UNNotificationRequest]
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
    func add(_ request: UNNotificationRequest) async throws
    func setBadgeCount(_ newBadgeCount: Int) async throws
}

extension UNUserNotificationCenter: DeliveredNotifications {
    public func deliveredRequests() async -> [UNNotificationRequest] {
        await deliveredNotifications().map(\.request)
    }
}
