//
//  NotificationService.swift
//  ArtemisNotificationExtension
//
//  Created by Anian Schleyer on 14.11.24.
//  Copyright © 2024 TUM. All rights reserved.
//

import Notifications
import PushNotifications
@preconcurrency import UserNotifications

class NotificationService: UNNotificationServiceExtension {

    private var completion: NotificationCompletion?
    private var preparation: Task<Void, Never>?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let identifier = request.identifier
        let completion = NotificationCompletion(original: request.content, mayDeliver: { content in
            PushNotificationResponseHandler.belongsToStoredSession(userInfo: content.userInfo)
        }, willDeliver: { content, replacedIdentifiers in
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: Array(replacedIdentifiers))
            return NotificationDuplicates.shared.deliver(content, identifier: identifier)
        }, contentHandler: contentHandler)
        self.completion = completion

        // Decrypt notification and deliver it
        let payload = request.content.userInfo
        guard let bestAttemptContent = request.content.mutableCopy() as? UNMutableNotificationContent,
              let payloadString = payload["payload"] as? String,
              let initVector = payload["iv"] as? String else {
            completion.complete()
            return
        }

        preparation = Task {
            let extracted = await PushNotificationHandler
                .extractNotification(from: payloadString, iv: initVector) ?? bestAttemptContent
            completion.update(extracted)

            await NotificationBadge().removePastDue()

            // The server pushes an announcement that mentions the user twice, but it must appear once.
            let merged = await Self.merge(extracted, identifier: identifier, waits: true, completion: completion)
            var content = await Self.addCommunicationInfo(to: merged)
            completion.update(content)

            // Last, because it has to be loaded. If the time runs out, the notification appears without it.
            await PushNotificationHandler.addAttachment(to: content)
            completion.update(content)

            // The other push may have appeared while this one was prepared.
            let remerged = await Self.merge(content, identifier: identifier, waits: false, completion: completion)
            if remerged !== content {
                content = await Self.addCommunicationInfo(to: remerged)
                completion.update(content)
                await PushNotificationHandler.addAttachment(to: content)
            }
            completion.complete(with: content)
        }
    }

    /// Merges `content` with the delivered notification of the same message, which is removed once this one is delivered.
    private static func merge(_ content: UNMutableNotificationContent,
                              identifier: String,
                              waits: Bool,
                              completion: NotificationCompletion) async -> UNMutableNotificationContent {
        let notificationCenter = UNUserNotificationCenter.current()
        let merged = await NotificationDuplicates.shared.merge(content, identifier: identifier, waits: waits) {
            await notificationCenter.deliveredRequests()
        }
        completion.update(merged.content, replacing: merged.replacedIdentifiers)
        // iOS sets the app badge from the content of a delivered notification.
        await NotificationBadge().setBadge(of: merged.content, identifier: identifier, replacing: merged.replacedIdentifiers)
        completion.update(merged.content)
        return merged.content
    }

    /// Adds the sender and the conversation, or returns `content` if it is about no message.
    private static func addCommunicationInfo(to content: UNMutableNotificationContent) async -> UNMutableNotificationContent {
        // This also changes the texts of `content` in place.
        guard let intent = await PushNotificationHandler.getCommunicationIntent(for: content),
              // If the sender cannot be added, the notification still shows its texts.
              let communicationContent = try? content.updating(from: intent) else {
            return content
        }
        return communicationContent.mutableCopy() as? UNMutableNotificationContent ?? content
    }

    override func serviceExtensionTimeWillExpire() {
        // Called just before the extension will be terminated by the system.
        // Deliver the latest transformed content, otherwise the original push payload would be used.
        completion?.complete()
        preparation?.cancel()
    }
}
