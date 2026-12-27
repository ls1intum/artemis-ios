//
//  QueuedMessageFailureNotifying.swift
//  ArtemisKit
//

import Foundation

/// Tells the user that a queued message will not be sent without them. A protocol, so that tests see the
/// notifications instead of the notification center.
@MainActor
protocol QueuedMessageFailureNotifying {
    func notifyFailure(of text: String, route: QueuedMessageRoute, clientID: UUID, sessionID: UUID)
    func removeFailure(clientID: UUID)
}
