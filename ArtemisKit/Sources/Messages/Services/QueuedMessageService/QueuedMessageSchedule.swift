//
//  QueuedMessageSchedule.swift
//  ArtemisKit
//

import Foundation

/// What the sender of queued messages knows beyond the store during one launch: which messages are being sent, which
/// wait, and which results are not stored yet. It decides which messages are due.
struct QueuedMessageSchedule {
    /// Like Android, a message is given up after this many failed attempts that count.
    static let attemptLimit = 7
    /// The wait before the next attempt grows by this much with every failed attempt, like Android's linear backoff.
    static let retryStep: TimeInterval = 10

    /// A message to send now.
    struct Send {
        let message: any QueuedMessage
        let clientID: UUID
        let route: QueuedMessageRoute
        /// The user sends the message again after it failed finally.
        let isRetry: Bool
    }

    /// What to do next for a message that is due.
    enum Work {
        case send(Send)
        /// The message was queued before its request was stored, so its conversation is loaded first.
        case load(clientID: UUID, route: QueuedMessageRoute)
        /// The message waits for its next attempt.
        case wait(until: Date)
    }

    /// Messages that are being sent or whose conversation is being loaded. Reserved before any suspension.
    var reserved: Set<UUID> = []
    /// Messages that the server refused for the credentials of this session. They wait for the next launch.
    var blockedByAuthentication: Set<UUID> = []
    /// Messages that were not transmitted, and when to try again without counting an attempt.
    var notBefore: [UUID: Date] = [:]
    /// Results that could not be stored yet, by attempt. Their messages stay reserved, so they are never sent again
    /// meanwhile.
    var unrecorded: [UUID: UnrecordedResult] = [:]
    /// Messages that failed finally and that the user sends again, once the messages queued before them are done.
    var retryRequested: Set<UUID> = []

    /// A conversation or thread sends one message at a time: the oldest that has not failed finally, and once none is
    /// left, a message that failed finally and that the user sends again. `messages` are ordered oldest first.
    func dueWork(in messages: [any QueuedMessage], now: Date) -> [Work] {
        var busyRoutes = Set(messages.filter { $0.clientID.map(reserved.contains) ?? false }.compactMap(\.route))
        let routesWithPendingMessages = Set(messages.filter { !$0.hasFailedFinally }.compactMap(\.route))
        var work: [Work] = []
        for message in messages {
            guard let route = message.route, let clientID = message.clientID, !busyRoutes.contains(route) else {
                continue
            }
            let isRetry = message.hasFailedFinally && retryRequested.contains(clientID) && !routesWithPendingMessages.contains(route)
            guard !message.hasFailedFinally || isRetry else {
                continue
            }
            busyRoutes.insert(route)
            guard !blockedByAuthentication.contains(clientID) else {
                continue
            }
            if !isRetry, let date = nextAttemptDate(of: message, clientID: clientID), date > now {
                work.append(.wait(until: date))
            } else if message.requestData == nil {
                work.append(.load(clientID: clientID, route: route))
            } else {
                work.append(.send(Send(message: message, clientID: clientID, route: route, isRetry: isRetry)))
            }
        }
        return work
    }

    /// The next attempt waits `retryStep` times the failed attempts after the last failure, like Android.
    private func nextAttemptDate(of message: any QueuedMessage, clientID: UUID) -> Date? {
        let backoff = message.lastFailureDate.map { $0.addingTimeInterval(Self.retryStep * Double(message.failedAttempts)) }
        return [backoff, notBefore[clientID]].compactMap { $0 }.max()
    }

    /// Changes `message` for the result of an attempt, before it is stored.
    mutating func apply(_ result: QueuedMessageSendResult, to message: any QueuedMessage, clientID: UUID, now: Date) {
        switch result {
        case .sent:
            break
        case let .notSent(isFinal):
            message.failedAttempts += 1
            message.lastFailureDate = now
            message.hasFailedFinally = message.hasFailedFinally || isFinal || message.failedAttempts >= Self.attemptLimit
        case .uncertain:
            message.hasFailedFinally = true
        case .notTransmitted:
            notBefore[clientID] = now.addingTimeInterval(Self.retryStep)
        case .unauthorized:
            blockedByAuthentication.insert(clientID)
        }
    }
}

/// The end of an attempt, with what is needed to store and announce it, also later if it cannot be stored yet.
struct UnrecordedResult {
    let clientID: UUID
    let attemptID: UUID
    /// The login session that the attempt was made for.
    let sessionID: UUID
    let attempt: QueuedMessageAttempt
}
