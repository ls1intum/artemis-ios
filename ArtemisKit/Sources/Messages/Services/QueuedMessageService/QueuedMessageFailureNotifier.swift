//
//  QueuedMessageFailureNotifier.swift
//  ArtemisKit
//

import Common
import Foundation
import SwiftyBeaver
import UserNotifications

/// Shows a local notification for a queued message that failed finally. Tapping it opens the conversation, or the
/// thread of a reply, through the deep link handler, and only while the login session that queued it lasts.
struct QueuedMessageFailureNotifier: QueuedMessageFailureNotifying {
    /// The core modules keep these user info keys internal; they are the keys that the notification handling reads.
    private enum UserInfoKey {
        static let target = "target"
        static let sessionID = "sessionID"
    }

    static func identifier(clientID: UUID) -> String {
        "queued-message-failed-\(clientID.uuidString)"
    }

    static func content(of text: String, route: QueuedMessageRoute, sessionID: UUID) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        switch route.kind {
        case .message:
            content.title = String(localized: .queuedMessageFailedTitle)
            content.body = String(localized: .queuedMessageFailedBody(text))
        case .reply:
            content.title = String(localized: .queuedReplyFailedTitle)
            content.body = String(localized: .queuedReplyFailedBody(text))
        }
        content.sound = .default
        content.userInfo[UserInfoKey.target] = route.target
        content.userInfo[UserInfoKey.sessionID] = sessionID.uuidString
        return content
    }

    func notifyFailure(of text: String, route: QueuedMessageRoute, clientID: UUID, sessionID: UUID) {
        let request = UNNotificationRequest(identifier: Self.identifier(clientID: clientID),
                                            content: Self.content(of: text, route: route, sessionID: sessionID),
                                            trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                log.error(error)
            }
        }
    }

    func removeFailure(clientID: UUID) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.identifier(clientID: clientID)])
    }
}
