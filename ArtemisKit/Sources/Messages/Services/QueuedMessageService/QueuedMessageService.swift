//
//  QueuedMessageService.swift
//  ArtemisKit
//

import APIClient
import Common
import Foundation
import SharedModels
import SwiftyBeaver
import UserStore

/// Sends the queued messages and replies of the current login session, also while the app is in the background. It is
/// the one sender of queued messages: every trigger goes through it, and it sends a message only once at a time and in
/// the order of its conversation or thread.
@MainActor
protocol QueuedMessageService: AnyObject {
    /// Starts the uploads that are due. Called when a message was queued, when an upload finished, and when the app
    /// launches, becomes active or moves to the background.
    func dispatch() async
    /// Sends a message that failed finally once more, because the user asked for it.
    func retry(clientID: UUID) async
    /// Stops the uploads of a login session that ended.
    func sessionEnded(_ sessionID: UUID)
    /// Whether queued messages are left that have not failed finally.
    func hasPendingMessages() -> Bool
}

enum QueuedMessageServiceFactory {
    /// The one owner of the background session, which the system's events for it are handed to.
    @MainActor static let uploader = BackgroundQueuedMessageUploader(identifier: QueuedMessageServiceImpl.backgroundSessionIdentifier)

    @MainActor static let shared: QueuedMessageService = QueuedMessageServiceImpl(
        repository: .shared,
        uploader: uploader,
        notifier: QueuedMessageFailureNotifier(),
        loginSession: UserSessionFactory.shared)
}

extension Foundation.Notification.Name {
    /// Posted when a queued message was sent or its state changed.
    static let queuedMessagesDidChange = Foundation.Notification.Name("QueuedMessagesDidChange")
}

extension NotificationCenter {
    /// Shows a sent queued message in an open conversation at once, like a message sent with `MessagesService`.
    @MainActor
    func postSentMessage(from body: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customISO8601
        do {
            let message = try decoder.decode(Message.self, from: body)
            post(name: .newMessageSent, object: nil, userInfo: ["message": message])
        } catch {
            // The websocket and the next load still show the message.
            log.error(error)
        }
    }
}
