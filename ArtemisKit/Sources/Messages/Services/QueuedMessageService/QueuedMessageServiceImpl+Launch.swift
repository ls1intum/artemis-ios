//
//  QueuedMessageServiceImpl+Launch.swift
//  ArtemisKit
//

import Common
import Foundation
import SwiftyBeaver

/// Settles the attempts of an earlier launch, and reads the queue.
extension QueuedMessageServiceImpl {
    /// Settles the attempts of an earlier launch once, before anything is sent. The app ended before it saw how they
    /// ended, so they may have reached the server, and their messages are not sent again without the user (NET-9).
    /// Returns `false` while the queue cannot be read; nothing may be sent then, and the next call tries again.
    func prepare() -> Bool {
        guard !isPrepared else {
            return true
        }
        guard let sessionID = loginSession.sessionID else {
            // Nothing is sent without a session, and the queue of an ended one was removed.
            return false
        }
        do {
            for message in try readQueue() {
                guard let attemptID = message.sendAttemptID, let clientID = message.clientID else {
                    continue
                }
                schedule.reserved.insert(clientID)
                settle(UnrecordedResult(clientID: clientID, attemptID: attemptID, sessionID: sessionID, attempt: .init(result: .uncertain)))
            }
        } catch {
            log.error(error)
            return false
        }
        isPrepared = true
        return true
    }

    /// The queued messages of the session, oldest first, or none if the queue cannot be read.
    func queuedMessages() -> [any QueuedMessage] {
        do {
            return try readQueue()
        } catch {
            log.error(error)
            return []
        }
    }

    /// Throws if the queue cannot be read, which must never pass for a message that is gone.
    func queuedMessage(clientID: UUID) throws -> (any QueuedMessage)? {
        try readQueue().first { $0.clientID == clientID }
    }

    private func readQueue() throws -> [any QueuedMessage] {
        guard let host = host() else {
            throw URLError(.userAuthenticationRequired)
        }
        return try repository.fetchQueuedMessages(host: host)
    }
}
