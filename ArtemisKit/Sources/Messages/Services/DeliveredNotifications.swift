//
//  DeliveredNotifications.swift
//  ArtemisKit
//

import UserNotifications

/// The notifications in Notification Center that a notification action changes. Tests use their own list instead of
/// the system's notification center.
protocol DeliveredNotifications: Sendable {
    func deliveredRequests() async -> [UNNotificationRequest]
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
    func add(_ request: UNNotificationRequest) async throws
}

extension UNUserNotificationCenter: DeliveredNotifications {
    func deliveredRequests() async -> [UNNotificationRequest] {
        await deliveredNotifications().map(\.request)
    }
}
