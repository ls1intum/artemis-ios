//
//  QueuedMessageServiceImpl.swift
//  ArtemisKit
//

import Common
import Foundation
import SharedModels
import SwiftyBeaver
import UserStore

@MainActor
final class QueuedMessageServiceImpl: QueuedMessageService {
    /// An attempt that has not ended yet, and the work that stores its end.
    struct RunningAttempt {
        let attempt: Task<QueuedMessageAttempt, Never>
        let handling: Task<Void, Never>
    }

    let repository: MessagesRepository
    let loginSession: MessagesLoginSession
    /// The host of the server of the session, whose queue is sent.
    let host: @MainActor () -> String?
    private let transport: QueuedMessageTransport
    private let notifier: QueuedMessageFailureNotifying
    private let loadConversations: @MainActor (Int) async -> DataState<[Conversation]>
    private let now: @MainActor () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let saveQueueChange: @MainActor () throws -> Void

    /// Whether the attempts of an earlier launch were settled.
    var isPrepared = false
    var schedule = QueuedMessageSchedule()
    /// The attempts that have not ended yet, by message.
    private(set) var runningAttempts: [UUID: RunningAttempt] = [:]
    /// Loads of the conversation of messages queued before their request was stored, by message.
    private var hydrations: [UUID: Task<Void, Never>] = [:]
    /// Sends again once the wait of the next message is over.
    private var wakeUp: Task<Void, Never>?

    init(repository: MessagesRepository,
         transport: QueuedMessageTransport,
         notifier: QueuedMessageFailureNotifying,
         loginSession: MessagesLoginSession,
         host: @escaping @MainActor () -> String? = { UserSessionFactory.shared.institution?.baseURL?.host() },
         loadConversations: @escaping @MainActor (Int) async -> DataState<[Conversation]> = {
             await MessagesServiceFactory.shared.getConversations(for: $0)
         },
         now: @escaping @MainActor () -> Date = { .now },
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         saveQueueChange: (@MainActor () throws -> Void)? = nil) {
        self.repository = repository
        self.transport = transport
        self.notifier = notifier
        self.loginSession = loginSession
        self.host = host
        self.loadConversations = loadConversations
        self.now = now
        self.sleep = sleep
        self.saveQueueChange = saveQueueChange ?? { try repository.saveQueueChange() }
    }

    func dispatch() async {
        guard prepare() else {
            return
        }
        recordUnrecorded()
        startDueWork()
        // Waits for the loads of messages without their request, also those another call started, so that background
        // time lasts until they are being sent. Cancelling the waiting work cancels the loads.
        while !hydrations.isEmpty, !Task.isCancelled {
            let running = Array(hydrations.values)
            await withTaskCancellationHandler {
                for hydration in running {
                    await hydration.value
                }
            } onCancel: {
                running.forEach { $0.cancel() }
            }
            startDueWork()
        }
    }

    func retry(clientID: UUID) async {
        guard prepare(), let message = try? queuedMessage(clientID: clientID), message.hasFailedFinally else {
            return
        }
        schedule.retryRequested.insert(clientID)
        schedule.notBefore[clientID] = nil
        await dispatch()
    }

    func sessionEnded(_ sessionID: UUID) {
        runningAttempts.values.forEach { $0.attempt.cancel() }
        runningAttempts.removeAll()
        wakeUp?.cancel()
        wakeUp = nil
        hydrations.values.forEach { $0.cancel() }
        hydrations.removeAll()
        schedule = QueuedMessageSchedule()
    }

    func hasPendingMessages() -> Bool {
        !runningAttempts.isEmpty || queuedMessages().contains { !$0.hasFailedFinally }
    }
}

// MARK: - Sending

private extension QueuedMessageServiceImpl {
    /// Starts what is due. Work that was cancelled, such as expired background time, starts nothing that would outlive
    /// it.
    func startDueWork() {
        guard !Task.isCancelled, let sessionID = loginSession.sessionID else {
            return
        }
        var nextDate: Date?
        for work in schedule.dueWork(in: queuedMessages(), now: now()) {
            switch work {
            case let .send(due):
                send(due, sessionID: sessionID)
            case let .load(clientID, route):
                schedule.reserved.insert(clientID)
                hydrations[clientID] = Task {
                    await hydrate(clientID: clientID, route: route, sessionID: sessionID)
                    hydrations[clientID] = nil
                }
            case let .wait(date):
                nextDate = min(nextDate ?? date, date)
            }
        }
        scheduleWakeUp(at: nextDate)
    }

    func scheduleWakeUp(at date: Date?) {
        wakeUp?.cancel()
        wakeUp = date.map { date in
            let duration = Duration.seconds(date.timeIntervalSince(now()))
            return Task { [weak self, sleep] in
                do {
                    try await sleep(duration)
                } catch {
                    // Replaced by a newer wait, or the session ended.
                    return
                }
                guard !Task.isCancelled else {
                    return
                }
                // The wait is over, so the work it starts must not end with it.
                self?.wakeUp = nil
                await self?.dispatch()
            }
        }
    }

    func send(_ due: QueuedMessageSchedule.Send, sessionID: UUID) {
        let (message, clientID) = (due.message, due.clientID)
        loginSession.performIfCurrent(sessionID) {
            guard let body = message.requestData else {
                return
            }
            // The attempt is stored right before it starts, so a later launch knows that the message may have been sent.
            let attemptID = UUID()
            message.sendAttemptID = attemptID
            do {
                try saveQueueChange()
            } catch {
                log.error(error)
                return
            }
            schedule.reserved.insert(clientID)
            if due.isRetry {
                schedule.retryRequested.remove(clientID)
            }
            let attempt = transport.send(body, to: due.route, sessionID: sessionID)
            let handling = Task {
                let end = UnrecordedResult(clientID: clientID, attemptID: attemptID, sessionID: sessionID, attempt: await attempt.value)
                await handle(end)
            }
            runningAttempts[clientID] = RunningAttempt(attempt: attempt, handling: handling)
        }
    }

    /// Gives a message queued before the request was stored its request, from the conversation that the server lists.
    func hydrate(clientID: UUID, route: QueuedMessageRoute, sessionID: UUID) async {
        let conversations = await UserSession.withRequiredSession(sessionID) {
            await loadConversations(route.courseId)
        }
        schedule.reserved.remove(clientID)
        loginSession.performIfCurrent(sessionID) {
            guard case let .done(list) = conversations, let message = try? queuedMessage(clientID: clientID) else {
                loadLater(clientID: clientID)
                return
            }
            guard message.requestData == nil else {
                return
            }
            guard let conversation = list.first(where: { $0.id == Int64(route.conversationId) }) else {
                // The user can no longer post there, which no automatic attempt changes.
                schedule.retryRequested.remove(clientID)
                record(.notSent(isFinal: true), for: message, clientID: clientID, sessionID: sessionID)
                return
            }
            do {
                message.requestData = try QueuedMessageRequestBody.message(courseId: route.courseId, conversation: conversation, text: message.text)
                try saveQueueChange()
            } catch {
                log.error(error)
                loadLater(clientID: clientID)
            }
        }
    }

    func loadLater(clientID: UUID) {
        schedule.notBefore[clientID] = now().addingTimeInterval(QueuedMessageSchedule.retryStep)
    }
}

// MARK: - Results

extension QueuedMessageServiceImpl {
    /// Stores what an attempt changed, and only then tells the user. Returns whether the change was saved.
    @discardableResult
    func record(_ result: QueuedMessageSendResult, for message: any QueuedMessage, clientID: UUID, sessionID: UUID) -> Bool {
        let hadFailedFinally = message.hasFailedFinally
        let route = message.route
        let text = message.text
        schedule.apply(result, to: message, clientID: clientID, now: now())
        if result == .sent {
            repository.delete(queuedMessage: message)
        } else {
            message.sendAttemptID = nil
        }
        do {
            try saveQueueChange()
        } catch {
            log.error(error)
            return false
        }
        if result == .sent {
            notifier.removeFailure(clientID: clientID)
        } else if !hadFailedFinally, message.hasFailedFinally, let route {
            notifier.notifyFailure(of: text, route: route, clientID: clientID, sessionID: sessionID)
        }
        NotificationCenter.default.post(name: .queuedMessagesDidChange, object: nil)
        return true
    }

    /// Stores the end of an attempt once its message can be read, or drops it once the message is known to be gone or
    /// to have moved on to a newer attempt. Until then its message stays reserved, so it is never sent again meanwhile.
    func settle(_ entry: UnrecordedResult) {
        let clientID = entry.clientID
        let message: (any QueuedMessage)?
        do {
            message = try queuedMessage(clientID: clientID)
        } catch {
            log.error(error)
            schedule.unrecorded[entry.attemptID] = entry
            return
        }
        guard let message else {
            schedule.reserved.remove(clientID)
            return
        }
        // The end of an older attempt; the reservation belongs to the current one.
        guard message.sendAttemptID == entry.attemptID else {
            return
        }
        let isRecorded = loginSession.performIfCurrent(entry.sessionID) {
            record(entry.attempt.result, for: message, clientID: clientID, sessionID: entry.sessionID)
        }
        guard isRecorded != false else {
            schedule.unrecorded[entry.attemptID] = entry
            return
        }
        schedule.reserved.remove(clientID)
        if isRecorded == true, let sentMessage = entry.attempt.message {
            // Shows the sent message in an open conversation at once, like a message sent with `MessagesService`.
            NotificationCenter.default.post(name: .newMessageSent, object: nil, userInfo: ["message": sentMessage])
        }
    }
}

private extension QueuedMessageServiceImpl {
    func handle(_ end: UnrecordedResult) async {
        // After the session ended, the next one may already be sending its own messages.
        if loginSession.sessionID == end.sessionID {
            runningAttempts[end.clientID] = nil
        }
        settle(end)
        await dispatch()
    }

    func recordUnrecorded() {
        let entries = schedule.unrecorded
        schedule.unrecorded.removeAll()
        entries.values.forEach(settle)
    }
}
