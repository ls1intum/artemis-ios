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

    /// A message to upload, not before `earliestBeginDate`.
    struct Upload {
        let message: any QueuedMessage
        let clientID: UUID
        let route: QueuedMessageRoute
        let earliestBeginDate: Date?
        /// The user sends the message again after it failed finally.
        let isRetry: Bool
    }

    /// What to do next for a message that is due.
    enum Work {
        case upload(Upload)
        /// The message was queued before its request was stored, so its conversation is loaded first.
        case load(clientID: UUID, route: QueuedMessageRoute)
    }

    /// Messages that an upload or a load of their conversation is sending. Reserved before any suspension.
    var reserved: Set<UUID> = []
    /// Uploads of an earlier launch that the system does not list, by attempt; they may still report their end.
    var awaitedAttempts: [UUID: UUID] = [:]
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
            if message.requestData == nil {
                if notBefore[clientID].map({ $0 <= now }) ?? true {
                    work.append(.load(clientID: clientID, route: route))
                }
                continue
            }
            let earliestBeginDate = isRetry ? nil : earliestBeginDate(of: message, clientID: clientID, now: now)
            work.append(.upload(Upload(message: message, clientID: clientID, route: route, earliestBeginDate: earliestBeginDate, isRetry: isRetry)))
        }
        return work
    }

    /// The next attempt waits `retryStep` times the failed attempts after the last failure, like Android.
    func earliestBeginDate(of message: any QueuedMessage, clientID: UUID, now: Date) -> Date? {
        let backoff = message.lastFailureDate.map { $0.addingTimeInterval(Self.retryStep * Double(message.failedAttempts)) }
        let date = [backoff, notBefore[clientID]].compactMap { $0 }.max()
        return date.flatMap { $0 > now ? $0 : nil }
    }

    /// Changes `message` for the result of an attempt, before it is stored.
    mutating func apply(_ result: QueuedMessageSendResult, to message: any QueuedMessage, clientID: UUID, now: Date) {
        switch result {
        case .sent:
            break
        case let .notSent(_, isFinal):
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

/// A result of an upload that could not be stored yet, with what is needed to store and announce it later.
struct UnrecordedResult {
    let tag: QueuedMessageUploadTag
    let result: QueuedMessageSendResult
    let keepsAttempt: Bool
    let body: Data
}
