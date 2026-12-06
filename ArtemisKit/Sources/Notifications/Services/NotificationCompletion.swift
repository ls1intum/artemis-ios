//
//  NotificationCompletion.swift
//  ArtemisKit
//

import os
import UserNotifications

/// Delivers the content of a notification service extension exactly once.
///
/// `didReceive` and `serviceExtensionTimeWillExpire` may both try to complete, possibly at the same time. Content
/// published with `update(_:)` is copied, so later changes to the original object cannot alter what is delivered.
/// `@unchecked Sendable` because the mutable state is only accessed under the lock.
public final class NotificationCompletion: @unchecked Sendable {

    private struct State {
        var contentHandler: ((UNNotificationContent) -> Void)?
        var latestContent: UNNotificationContent
    }

    private let state: OSAllocatedUnfairLock<State>

    public init(original: UNNotificationContent, contentHandler: @escaping (UNNotificationContent) -> Void) {
        let snapshot = original.copy() as? UNNotificationContent ?? original
        state = OSAllocatedUnfairLock(uncheckedState: State(contentHandler: contentHandler, latestContent: snapshot))
    }

    /// Publishes transformed content as the one to deliver on expiry. Ignored after completion.
    public func update(_ content: UNNotificationContent) {
        let snapshot = content.copy() as? UNNotificationContent ?? content
        state.withLockUnchecked { state in
            guard state.contentHandler != nil else {
                return
            }
            state.latestContent = snapshot
        }
    }

    /// Delivers `content`, or the latest published content when `nil`. Only the first call has an effect.
    public func complete(with content: UNNotificationContent? = nil) {
        let snapshot = content.map { $0.copy() as? UNNotificationContent ?? $0 }
        let delivery: (handler: (UNNotificationContent) -> Void, content: UNNotificationContent)? = state.withLockUnchecked { state in
            guard let handler = state.contentHandler else {
                return nil
            }
            state.contentHandler = nil
            return (handler, snapshot ?? state.latestContent)
        }
        if let delivery {
            delivery.handler(delivery.content)
        }
    }
}
