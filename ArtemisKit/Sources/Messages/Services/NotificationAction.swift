//
//  NotificationAction.swift
//  ArtemisKit
//

import Common
import PushNotifications
@preconcurrency import UserNotifications

/// An action triggered from a notification: its work, and for replies how to keep the text if it may not have arrived.
public struct NotificationAction: Sendable {
    /// The login session of the notification. The action only acts while it lasts.
    let session: NotificationActionSession
    let keep: (@MainActor @Sendable (MessagesRepository) -> AppendedSegment?)?
    let perform: @Sendable () async -> NotificationActionOperation.Outcome

    /// A reply to the thread of the notified message, or `nil` if the thread cannot be determined. The caller then
    /// opens the message instead, because an answer sent to a guessed post would end up in the wrong thread.
    @MainActor
    public static func reply(responseText: String,
                             info: PushNotificationCommunicationInfo,
                             userInfo: [AnyHashable: Any],
                             sessionID: UUID?) -> NotificationAction? {
        guard let parentPostId = PushNotificationResponseHandler.parentPostId(info: info, userInfo: userInfo) else {
            return nil
        }
        return NotificationAction(session: NotificationActionSession(sessionID: sessionID), keep: { repository in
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
    /// The mute belongs to `sessionID`, the login session of the notification.
    @MainActor
    public static func muteChannel(info: PushNotificationCommunicationInfo,
                                   request: UNNotificationRequest,
                                   sessionID: UUID?) -> NotificationAction {
        let session = NotificationActionSession(sessionID: sessionID)
        return NotificationAction(session: session, keep: nil) {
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
    /// The action belongs to `sessionID`, the login session of the notification.
    @MainActor
    public static func markAsRead(info: PushNotificationCommunicationInfo,
                                  request: UNNotificationRequest,
                                  sessionID: UUID?) -> NotificationAction {
        let session = NotificationActionSession(sessionID: sessionID)
        return NotificationAction(session: session, keep: nil) {
            let isRead = await NotificationMessageResponseHandler.markAsRead(info: info, request: request, session: session) {
                await MessagesServiceFactory.shared.markConversationAsRead(for: info.courseId, and: Int64(info.channelId))
            }
            return isRead ? .done : .failed
        }
    }

    /// Removes the notification of a course update without opening it. The server does not know its read state.
    @MainActor
    public static func removeNotification(sessionID: UUID?, remove: @escaping @Sendable () async -> Void) -> NotificationAction {
        NotificationAction(session: NotificationActionSession(sessionID: sessionID), keep: nil) {
            await remove()
            return .done
        }
    }

    @MainActor
    public static func saveMessage(info: PushNotificationCommunicationInfo, sessionID: UUID?) -> NotificationAction {
        NotificationAction(session: NotificationActionSession(sessionID: sessionID), keep: nil) {
            await NotificationMessageResponseHandler.saveMessage(info: info)
            return .done
        }
    }
}
