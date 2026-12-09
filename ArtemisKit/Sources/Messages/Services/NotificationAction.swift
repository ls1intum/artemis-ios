//
//  NotificationAction.swift
//  ArtemisKit
//

import PushNotifications

/// An action triggered from a notification: its work, and for replies how to keep the text if it may not have arrived.
public struct NotificationAction {
    let keep: (@MainActor (MessagesRepository) -> AppendedSegment?)?
    let perform: () async -> NotificationActionOperation.Outcome

    public static func reply(responseText: String, info: PushNotificationCommunicationInfo) -> NotificationAction {
        NotificationAction(keep: { repository in
            NotificationMessageResponseHandler.keepAsDraft(responseText: responseText, info: info, repository: repository)
        }, perform: {
            await NotificationMessageResponseHandler.handle(responseText: responseText, info: info) ? .sent : .failed
        })
    }

    public static func muteChannel(info: PushNotificationCommunicationInfo) -> NotificationAction {
        NotificationAction(keep: nil) {
            await NotificationMessageResponseHandler.muteChannel(info: info)
            return .done
        }
    }

    public static func saveMessage(info: PushNotificationCommunicationInfo) -> NotificationAction {
        NotificationAction(keep: nil) {
            await NotificationMessageResponseHandler.saveMessage(info: info)
            return .done
        }
    }
}
