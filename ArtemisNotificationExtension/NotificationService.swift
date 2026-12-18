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

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let completion = NotificationCompletion(original: request.content, contentHandler: contentHandler)
        self.completion = completion

        // Decrypt notification and deliver it
        let payload = request.content.userInfo
        guard let bestAttemptContent = request.content.mutableCopy() as? UNMutableNotificationContent,
              let payloadString = payload["payload"] as? String,
              let initVector = payload["iv"] as? String else {
            completion.complete()
            return
        }

        let identifier = request.identifier
        Task {
            let content = await PushNotificationHandler
                .extractNotification(from: payloadString, iv: initVector) ?? bestAttemptContent
            completion.update(content)

            // iOS sets the app badge from the content of a delivered notification.
            await NotificationBadge().setBadge(of: content, identifier: identifier)
            completion.update(content)

            // Add communication notification info. This also changes `content` in place, so publish it again.
            let intent = await PushNotificationHandler.getCommunicationIntent(for: content)
            completion.update(content)
            // If the communication info cannot be added, the already transformed content is still delivered below.
            if let intent, let communicationContent = try? content.updating(from: intent) {
                completion.complete(with: communicationContent)
                return
            }

            completion.complete(with: content)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        // Called just before the extension will be terminated by the system.
        // Deliver the latest transformed content, otherwise the original push payload would be used.
        completion?.complete()
    }
}
