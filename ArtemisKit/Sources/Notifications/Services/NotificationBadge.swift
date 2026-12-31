//
//  NotificationBadge.swift
//  ArtemisKit
//

import Common
import Foundation
import PushNotifications
import SwiftyBeaver
import UserNotifications

/// The app icon badge, which shows how many message notifications are still in Notification Center.
///
/// iOS does not change the badge when notifications are removed, so every removal goes through `remove(_:)`, and the
/// badge of a new message notification is set before it is delivered. Only message notifications count, because the
/// other ones, such as the session expiry reminder, do not wait to be read.
public struct NotificationBadge: Sendable {

    private let notifications: DeliveredNotifications

    public init(notifications: DeliveredNotifications = UNUserNotificationCenter.current()) {
        self.notifications = notifications
    }

    /// Whether a notification with `userInfo` is about a message.
    public static func isMessage(userInfo: [AnyHashable: Any]) -> Bool {
        PushNotificationResponseHandler.getConversationId(from: userInfo) != nil
    }

    /// Sets the badge of `content`, a message notification about to be delivered as `identifier`, to the message
    /// notifications in Notification Center and this one. Other content keeps its badge.
    /// - Parameter replacedIdentifiers: The notifications that this one takes the place of. They are left out of the count,
    /// because Notification Center may still list them right after their removal.
    public func setBadge(of content: UNMutableNotificationContent, identifier: String, replacing replacedIdentifiers: Set<String> = []) async {
        guard Self.isMessage(userInfo: content.userInfo) else {
            return
        }
        // A notification that replaces one with the same identifier must not count twice.
        let count = await count(excluding: replacedIdentifiers.union([identifier])) + 1
        content.badge = NSNumber(value: count)
    }

    /// Removes the notifications `identifiers` and sets the badge to the message notifications that remain. They are
    /// left out of the count, because Notification Center may still list them right after the removal.
    public func remove(_ identifiers: [String]) async {
        notifications.removeDeliveredNotifications(withIdentifiers: identifiers)
        await update(excluding: Set(identifiers))
    }

    /// Removes the delivered notifications of the conversations `conversationIds`, because they were read, and sets the
    /// badge like `remove(_:)`.
    public func remove(ofConversations conversationIds: Set<Int64>) async {
        let identifiers = await notifications.deliveredRequests()
            .filter { request in
                guard let conversationId = PushNotificationResponseHandler.getConversationId(from: request.content.userInfo) else {
                    return false
                }
                return conversationIds.contains(Int64(conversationId))
            }
            .map(\.identifier)
        await remove(identifiers)
    }

    /// Sets the badge to the message notifications in Notification Center, so that it no longer counts those the user
    /// cleared there, which iOS does not report to the app.
    public func update() async {
        await update(excluding: [])
    }

    private func update(excluding identifiers: Set<String>) async {
        let count = await count(excluding: identifiers)
        do {
            try await notifications.setBadgeCount(count)
        } catch {
            log.error("Could not set the app badge: \(error)")
        }
    }

    private func count(excluding identifiers: Set<String>) async -> Int {
        await notifications.deliveredRequests()
            .filter { !identifiers.contains($0.identifier) && Self.isMessage(userInfo: $0.content.userInfo) }
            .count
    }
}
