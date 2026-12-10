//
//  NotificationMessageResponseHandler.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 22.02.25.
//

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

    public static func muteChannel(info: PushNotificationCommunicationInfo) async {
        let service = MessagesServiceFactory.shared
        let courseId = info.courseId
        let channelId = info.channelId
        _ = await service.updateIsConversationMuted(for: courseId, and: Int64(channelId), isMuted: true)

        // Remove all notifications from muted channel
        let notifications = await UNUserNotificationCenter.current().deliveredNotifications()
        let notificationsForChannel = notifications.filter {
            PushNotificationResponseHandler.getConversationId(from: $0.request.content.userInfo) == channelId
        }.map { $0.request.identifier }

        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: notificationsForChannel)
    }

    public static func saveMessage(info: PushNotificationCommunicationInfo) async {
        let service = MessagesServiceFactory.shared
        let type = info.isReply ? PostType.answer : PostType.post
        _ = await service.addSavedPost(with: Int64(info.messageId), of: type)
    }
}
