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

    private typealias Delivery = (handler: (UNNotificationContent) -> Void, content: UNNotificationContent, replacedIdentifiers: Set<String>)

    private struct State {
        var contentHandler: ((UNNotificationContent) -> Void)?
        var latestContent: UNNotificationContent
        var replacedIdentifiers: Set<String> = []
    }

    private let state: OSAllocatedUnfairLock<State>
    private let original: UNNotificationContent
    private let mayDeliver: @Sendable (UNNotificationContent) -> Bool
    private let willDeliver: @Sendable (UNNotificationContent, Set<String>) -> UNNotificationContent

    /// - Parameters:
    ///   - mayDeliver: Whether the transformed content may still be shown. Preparing it takes time, in which the user may
    ///   log out. The original content, which tells nothing, is delivered instead.
    ///   - willDeliver: Called once, right before the transformed content is delivered, with it and the identifiers of the
    ///   notifications that it replaces. Returns the content to deliver. A preparation that goes on after the expiry thus
    ///   changes nothing any more.
    public init(original: UNNotificationContent,
                mayDeliver: @escaping @Sendable (UNNotificationContent) -> Bool = { _ in true },
                willDeliver: @escaping @Sendable (UNNotificationContent, Set<String>) -> UNNotificationContent = { content, _ in content },
                contentHandler: @escaping (UNNotificationContent) -> Void) {
        let snapshot = original.copy() as? UNNotificationContent ?? original
        self.original = snapshot
        self.mayDeliver = mayDeliver
        self.willDeliver = willDeliver
        state = OSAllocatedUnfairLock(uncheckedState: State(contentHandler: contentHandler, latestContent: snapshot))
    }

    /// Publishes transformed content as the one to deliver on expiry. Ignored after completion.
    /// - Parameter replacedIdentifiers: Further notifications that the content replaces.
    public func update(_ content: UNNotificationContent, replacing replacedIdentifiers: Set<String> = []) {
        let snapshot = content.copy() as? UNNotificationContent ?? content
        state.withLockUnchecked { state in
            guard state.contentHandler != nil else {
                return
            }
            state.latestContent = snapshot
            state.replacedIdentifiers.formUnion(replacedIdentifiers)
        }
    }

    /// Delivers `content`, or the latest published content when `nil`. Only the first call has an effect.
    public func complete(with content: UNNotificationContent? = nil) {
        let snapshot = content.map { $0.copy() as? UNNotificationContent ?? $0 }
        let delivery: Delivery? = state.withLockUnchecked { state in
            guard let handler = state.contentHandler else {
                return nil
            }
            state.contentHandler = nil
            return (handler, snapshot ?? state.latestContent, state.replacedIdentifiers)
        }
        if let delivery {
            guard mayDeliver(delivery.content) else {
                delivery.handler(original)
                return
            }
            delivery.handler(willDeliver(delivery.content, delivery.replacedIdentifiers))
        }
    }
}
