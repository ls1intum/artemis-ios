//
//  NotificationAction.swift
//  ArtemisKit
//

import Common
import PushNotifications
@preconcurrency import UserNotifications

/// An action triggered from a notification: its work, and for replies how to keep the text if it may not have arrived.
public struct NotificationAction: Sendable {
    let keep: (@MainActor @Sendable (MessagesRepository) -> AppendedSegment?)?
    let perform: @Sendable () async -> NotificationActionOperation.Outcome

    /// A reply to the thread of the notified message, or `nil` if the thread cannot be determined. The caller then
    /// opens the message instead, because an answer sent to a guessed post would end up in the wrong thread.
    public static func reply(responseText: String,
                             info: PushNotificationCommunicationInfo,
                             userInfo: [AnyHashable: Any]) -> NotificationAction? {
        guard let parentPostId = PushNotificationResponseHandler.parentPostId(info: info, userInfo: userInfo) else {
            return nil
        }
        return NotificationAction(keep: { repository in
            NotificationMessageResponseHandler.keepAsDraft(responseText: responseText,
                                                           info: info,
                                                           parentPostId: parentPostId,
                                                           repository: repository)
        }, perform: {
            let sent = await NotificationMessageResponseHandler.handle(responseText: responseText,
                                                                       info: info,
                                                                       parentPostId: parentPostId)
            return sent ? .sent : .failed
        })
    }

    /// Mutes the channel of the notification `request`; its notifications go away only if the server muted it.
    /// The mute belongs to the login in which it was chosen.
    @MainActor
    public static func muteChannel(info: PushNotificationCommunicationInfo, request: UNNotificationRequest) -> NotificationAction {
        let session = NotificationActionSession()
        return NotificationAction(keep: nil) {
            let mute = {
                await MessagesServiceFactory.shared.updateIsConversationMuted(for: info.courseId, and: Int64(info.channelId), isMuted: true)
            }
            let muted = await NotificationMessageResponseHandler.muteChannel(info: info,
                                                                             request: request,
                                                                             session: session,
                                                                             mute: mute)
            return muted ? .done : .failed
        }
    }

    /// Marks the conversation of the notification `request` as read; its notifications go away only if the server did it.
    /// The action belongs to the login in which it was chosen.
    @MainActor
    public static func markAsRead(info: PushNotificationCommunicationInfo, request: UNNotificationRequest) -> NotificationAction {
        let session = NotificationActionSession()
        return NotificationAction(keep: nil) {
            let isRead = await NotificationMessageResponseHandler.markAsRead(info: info, request: request, session: session) {
                await MessagesServiceFactory.shared.markConversationAsRead(for: info.courseId, and: Int64(info.channelId))
            }
            return isRead ? .done : .failed
        }
    }

    public static func saveMessage(info: PushNotificationCommunicationInfo) -> NotificationAction {
        NotificationAction(keep: nil) {
            await NotificationMessageResponseHandler.saveMessage(info: info)
            return .done
        }
    }
}
