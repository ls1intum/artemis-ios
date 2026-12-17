//
//  QueuedMessageServiceImpl+Launch.swift
//  ArtemisKit
//

import Common
import Foundation
import SwiftyBeaver

/// Takes over the uploads of an earlier launch, and reads the queue.
extension QueuedMessageServiceImpl {
    /// Takes over the uploads of an earlier launch once, before anything is sent: uploads of another session are
    /// cancelled, the others reserve their messages. A message whose stored attempt the system does not list stays
    /// reserved until that attempt reports its end, or until the grace period ends. Returns `false` while the queue
    /// cannot be read; nothing may be sent then, and the next call tries again.
    func prepare() async -> Bool {
        let preparation = preparation ?? Task { await reconcile() }
        self.preparation = preparation
        let isPrepared = await preparation.value
        if !isPrepared, self.preparation == preparation {
            self.preparation = nil
        }
        return isPrepared
    }

    /// An attempt of an earlier launch that never reported its end may have reached the server, so its message is not
    /// sent again without the user (NET-9). The attempt stays stored, so a late report that it was sent still counts.
    func expireAwaitedAttempts() {
        guard !schedule.awaitedAttempts.isEmpty, let sessionID = loginSession.sessionID else {
            return
        }
        // An attempt whose end was reported is left to its own handling, which may still be saving a success.
        let expired = schedule.awaitedAttempts.filter { attemptID, _ in
            !uploader.hasReceivedCompletion(of: attemptID) && schedule.unrecorded[attemptID] == nil
        }
        schedule.awaitedAttempts.removeAll()
        for (attemptID, clientID) in expired {
            let tag = QueuedMessageUploadTag(clientID: clientID, attemptID: attemptID, sessionID: sessionID)
            settle(UnrecordedResult(tag: tag, result: .uncertain, keepsAttempt: true, body: Data()))
        }
        Task {
            await dispatch()
        }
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
}

private extension QueuedMessageServiceImpl {
    func reconcile() async -> Bool {
        let uploads = await uploader.pendingUploads()
        let sessionID = loginSession.sessionID
        let messages: [any QueuedMessage]
        do {
            messages = try sessionID == nil ? [] : readQueue()
        } catch {
            log.error(error)
            return false
        }
        for tag in uploads where tag.sessionID == sessionID {
            schedule.reserved.insert(tag.clientID)
        }
        Set(uploads.map(\.sessionID)).subtracting([sessionID].compactMap { $0 }).forEach(uploader.cancelUploads(ofSession:))
        let attempts = Set(uploads.map(\.attemptID))
        for message in messages {
            guard let attemptID = message.uploadAttemptID, let clientID = message.clientID, !attempts.contains(attemptID) else {
                continue
            }
            schedule.awaitedAttempts[attemptID] = clientID
            schedule.reserved.insert(clientID)
        }
        if !schedule.awaitedAttempts.isEmpty {
            Task { [weak self, sleep] in
                // A cancelled sleep ends the grace period early, which only makes the messages uncertain sooner.
                try? await sleep(Self.markerGracePeriod)
                self?.expireAwaitedAttempts()
            }
        }
        return true
    }

    func readQueue() throws -> [any QueuedMessage] {
        guard let host = server()?.baseURL.host() else {
            throw URLError(.userAuthenticationRequired)
        }
        return try repository.fetchQueuedMessages(host: host)
    }
}
