//
//  QueuedMessageService.swift
//  ArtemisKit
//

import Common
import Foundation
import UserStore

/// Sends the queued messages and replies of the current login session, also while the app is in the background. It is
/// the one sender of queued messages: every trigger goes through it, and it sends a message only once at a time and in
/// the order of its conversation or thread.
@MainActor
protocol QueuedMessageService: AnyObject {
    /// Starts sending what is due, without waiting for the answers. Called when a message was queued, when an attempt
    /// ended or the wait for the next one is over, and when the app launches, becomes active or is in the background.
    func dispatch() async
    /// Sends a message that failed finally once more, because the user asked for it.
    func retry(clientID: UUID) async
    /// Stops sending for a login session that ended.
    func sessionEnded(_ sessionID: UUID)
    /// Whether messages are being sent or wait to be sent.
    func hasPendingMessages() -> Bool
}

enum QueuedMessageServiceFactory {
    @MainActor static let shared: QueuedMessageService = QueuedMessageServiceImpl(
        repository: .shared,
        transport: APIClientQueuedMessageTransport(),
        notifier: QueuedMessageFailureNotifier(),
        loginSession: UserSessionFactory.shared)
}

extension Foundation.Notification.Name {
    /// Posted when a queued message was sent or its state changed.
    static let queuedMessagesDidChange = Foundation.Notification.Name("QueuedMessagesDidChange")
}
