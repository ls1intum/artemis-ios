//
//  NotificationMessageResponseHandler.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 22.02.25.
//

import APIClient
import Common
import PushNotifications
import SharedModels
import UserNotifications
import UserStore

public struct NotificationMessageResponseHandler {
    /// Sends a reply from a notification to the thread of `parentPostId`. Returns whether the server accepted it.
    public static func handle(responseText: String,
                              info: PushNotificationCommunicationInfo,
                              parentPostId: Int) async -> Bool {
        var message = Message(id: Int64(parentPostId))
        message.conversation = .channel(conversation: .init(id: Int64(info.channelId)))
        let result = await MessagesServiceFactory.shared.sendAnswerMessage(for: info.courseId,
                                                                           message: message,
                                                                           content: responseText)
        if case .failure = result {
            return false
        }
        return true
    }

    /// Keeps a reply that may not have been sent as a draft of its thread, so the user can send it later.
    @MainActor
    static func keepAsDraft(responseText: String,
                            info: PushNotificationCommunicationInfo,
                            parentPostId: Int,
                            repository: MessagesRepository) -> AppendedSegment? {
        let host = UserSessionFactory.shared.institution?.baseURL?.host() ?? ""
        let key = draftKey(host: host, info: info, parentPostId: parentPostId)
        // If the draft cannot be stored, the reply is lost with the failed send; there is nobody to tell in the background.
        return try? repository.appendAnswerDraft(responseText, for: key)
    }

    /// Answer drafts belong to the root post of a thread, which is not the notified message for replies.
    static func draftKey(host: String, info: PushNotificationCommunicationInfo, parentPostId: Int) -> MessagesRepository.DraftKey {
        MessagesRepository.DraftKey(host: host,
                                    courseId: info.courseId,
                                    conversationId: info.channelId,
                                    messageId: parentPostId)
    }

    /// Mutes the channel of the notification `request` and returns whether the server accepted it. Only then are the
    /// channel's notifications removed. Otherwise the tapped notification is delivered again without sound, so the
    /// message stays visible and the user can mute again; iOS may have removed it when the action was chosen.
    static func muteChannel(info: PushNotificationCommunicationInfo,
                            request: UNNotificationRequest,
                            notifications: DeliveredNotifications = UNUserNotificationCenter.current(),
                            retryDelay: Duration = .seconds(2),
                            mute: () async -> NetworkResponse) async -> Bool {
        var response = await mute()
        if case .failure(let error) = response, isTransient(error) {
            // Muting sets a state, so a second request cannot do harm. It covers a short outage of the network or server.
            // Sleeping only throws when the task is cancelled, and then the second request fails fast anyway.
            try? await Task.sleep(for: retryDelay)
            response = await mute()
        }
        guard case .success = response else {
            await restore(request, in: notifications)
            return false
        }
        let identifiers = await notifications.deliveredRequests().filter {
            PushNotificationResponseHandler.getConversationId(from: $0.content.userInfo) == info.channelId
        }.map(\.identifier)
        notifications.removeDeliveredNotifications(withIdentifiers: identifiers)
        return true
    }

    /// Whether a failed request may succeed when it is sent again: no connection, a timeout, throttling or a server
    /// error. A status that `HTTPStatusCode` does not name, such as 408, 429 or 503, arrives without a code and counts
    /// as transient too, because repeating the request once is harmless.
    static func isTransient(_ error: Error) -> Bool {
        switch error as? APIClientError {
        case .networkError:
            return true
        case .httpURLResponseError(let statusCode, _):
            return statusCode == nil || statusCode == .internalServerError
        case .jhipsterError(let error):
            guard let status = error.status else {
                return false
            }
            return status == 408 || status == 429 || (500..<600).contains(status)
        default:
            return false
        }
    }

    /// Delivers `request` again under its identifier, so it replaces the notification if iOS kept it.
    private static func restore(_ request: UNNotificationRequest, in notifications: DeliveredNotifications) async {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            return
        }
        content.sound = nil
        content.interruptionLevel = .passive
        do {
            try await notifications.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil))
        } catch {
            log.error("Could not restore the notification of a channel that was not muted: \(error)")
        }
    }

    public static func saveMessage(info: PushNotificationCommunicationInfo) async {
        let service = MessagesServiceFactory.shared
        let type = info.isReply ? PostType.answer : PostType.post
        _ = await service.addSavedPost(with: Int64(info.messageId), of: type)
    }
}
