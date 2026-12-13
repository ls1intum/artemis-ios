//
//  NotificationAction.swift
//  ArtemisKit
//

import PushNotifications
import UserNotifications

/// An action triggered from a notification: its work, and for replies how to keep the text if it may not have arrived.
public struct NotificationAction {
    /// The login session of the notification. The action only acts while it lasts.
    let session: NotificationActionSession
    let keep: (@MainActor (MessagesRepository) -> AppendedSegment?)?
    let perform: () async -> NotificationActionOperation.Outcome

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

    @MainActor
    public static func saveMessage(info: PushNotificationCommunicationInfo, sessionID: UUID?) -> NotificationAction {
        NotificationAction(session: NotificationActionSession(sessionID: sessionID), keep: nil) {
            await NotificationMessageResponseHandler.saveMessage(info: info)
            return .done
        }
    }
}
