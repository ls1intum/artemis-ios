//
//  NotificationPresentation.swift
//  ArtemisKit
//

import Navigation
import PushNotifications
import UserNotifications

/// How a notification is presented while the app is in the foreground.
public enum NotificationPresentation {
    /// No presentation for a message the user can already see: a top-level message or mention while its conversation
    /// is on screen, an answer or a mention in an answer while its thread is on screen.
    @MainActor
    public static func options(for userInfo: [AnyHashable: Any],
                               isShowing: (VisibleCommunication) -> Bool) -> UNNotificationPresentationOptions {
        guard let info = PushNotificationResponseHandler.getCommunicationInfo(userInfo: userInfo),
              let communication = communication(of: info, userInfo: userInfo),
              isShowing(communication) else {
            return [.banner, .badge, .sound]
        }
        return []
    }

    /// The conversation or thread in which the notified message appears, or `nil` if the thread of an answer is unknown.
    static func communication(of info: PushNotificationCommunicationInfo, userInfo: [AnyHashable: Any]) -> VisibleCommunication? {
        let conversationId = Int64(info.channelId)
        guard info.isReply else {
            return .conversation(id: conversationId)
        }
        guard let postId = PushNotificationResponseHandler.parentPostId(info: info, userInfo: userInfo) else {
            return nil
        }
        return .thread(conversationId: conversationId, postId: Int64(postId))
    }
}
