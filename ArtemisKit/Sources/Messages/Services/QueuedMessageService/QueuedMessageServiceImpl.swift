//
//  QueuedMessageServiceImpl.swift
//  ArtemisKit
//

import APIClient
import Common
import Foundation
import SharedModels
import SwiftyBeaver
import UserStore

@MainActor
final class QueuedMessageServiceImpl: QueuedMessageService {
    static let backgroundSessionIdentifier = "\(Bundle.main.bundleIdentifier ?? "de.tum.cit.ase.artemis").queued-messages"
    /// How long an upload of an earlier launch may take to report its end before its message counts as uncertain.
    static let markerGracePeriod = Duration.seconds(30)

    let repository: MessagesRepository
    let uploader: QueuedMessageUploading
    let loginSession: MessagesLoginSession
    let server: @MainActor () -> QueuedMessageServer?
    let sleep: @Sendable (Duration) async throws -> Void
    private let notifier: QueuedMessageFailureNotifying
    private let loadConversations: @MainActor (Int) async -> DataState<[Conversation]>
    private let now: @MainActor () -> Date
    private let saveQueueChange: @MainActor () throws -> Void

    /// The take-over of the uploads of an earlier launch; `nil` until it succeeded, so a failed one is repeated.
    var preparation: Task<Bool, Never>?
    var schedule = QueuedMessageSchedule()
    /// Loads of the conversation of messages queued before their request was stored, by message.
    private var hydrations: [UUID: Task<Void, Never>] = [:]

    init(repository: MessagesRepository,
         uploader: QueuedMessageUploading,
         notifier: QueuedMessageFailureNotifying,
         loginSession: MessagesLoginSession,
         server: @escaping @MainActor () -> QueuedMessageServer? = { QueuedMessageServer.current() },
         loadConversations: @escaping @MainActor (Int) async -> DataState<[Conversation]> = {
             await MessagesServiceFactory.shared.getConversations(for: $0)
         },
         now: @escaping @MainActor () -> Date = { .now },
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         saveQueueChange: (@MainActor () throws -> Void)? = nil) {
        self.repository = repository
        self.uploader = uploader
        self.notifier = notifier
        self.loginSession = loginSession
        self.server = server
        self.loadConversations = loadConversations
        self.now = now
        self.sleep = sleep
        self.saveQueueChange = saveQueueChange ?? { try repository.saveQueueChange() }
        uploader.onCompletion = { [weak self] tag, outcome in
            await self?.handleCompletion(tag: tag, outcome: outcome)
        }
        uploader.onEventsDelivered = { [weak self] in
            self?.expireAwaitedAttempts()
        }
    }

    func dispatch() async {
        guard await prepare() else {
            return
        }
        recordUnrecorded()
        // Work that was cancelled, such as expired background time, still hands uploads to the system, but starts no
        // loads that would outlive it.
        startDueWork(startsLoads: !Task.isCancelled)
        // Waits for the loads of messages without their request, also those another call started, so that background
        // time lasts until their uploads exist. Cancelling the waiting work cancels the loads.
        while !hydrations.isEmpty, !Task.isCancelled {
            let running = Array(hydrations.values)
            await withTaskCancellationHandler {
                for hydration in running {
                    await hydration.value
                }
            } onCancel: {
                running.forEach { $0.cancel() }
            }
            startDueWork(startsLoads: !Task.isCancelled)
        }
    }

    func retry(clientID: UUID) async {
        guard await prepare(), let message = try? queuedMessage(clientID: clientID), message.hasFailedFinally else {
            return
        }
        schedule.retryRequested.insert(clientID)
        schedule.notBefore[clientID] = nil
        await dispatch()
    }

    func sessionEnded(_ sessionID: UUID) {
        uploader.cancelUploads(ofSession: sessionID)
        hydrations.values.forEach { $0.cancel() }
        hydrations.removeAll()
        schedule = QueuedMessageSchedule()
    }

    func hasPendingMessages() -> Bool {
        queuedMessages().contains { !$0.hasFailedFinally }
    }
}

// MARK: - Uploads

private extension QueuedMessageServiceImpl {
    func startDueWork(startsLoads: Bool) {
        guard let sessionID = loginSession.sessionID else {
            return
        }
        for work in schedule.dueWork(in: queuedMessages(), now: now()) {
            switch work {
            case let .upload(due):
                upload(due.message, clientID: due.clientID, route: due.route, sessionID: sessionID, earliestBeginDate: due.earliestBeginDate)
                if due.isRetry, schedule.reserved.contains(due.clientID) {
                    schedule.retryRequested.remove(due.clientID)
                }
            case let .load(clientID, route) where startsLoads:
                schedule.reserved.insert(clientID)
                hydrations[clientID] = Task {
                    await hydrate(clientID: clientID, route: route, sessionID: sessionID)
                    hydrations[clientID] = nil
                }
            case .load:
                break
            }
        }
    }

    func upload(_ message: any QueuedMessage, clientID: UUID, route: QueuedMessageRoute, sessionID: UUID, earliestBeginDate: Date?) {
        loginSession.performIfCurrent(sessionID) {
            guard let body = message.requestData, let request = server()?.request(for: route) else {
                return
            }
            let tag = QueuedMessageUploadTag(clientID: clientID, attemptID: UUID(), sessionID: sessionID)
            // The attempt is stored before the upload starts, so a later launch knows that it may have been sent.
            message.uploadAttemptID = tag.attemptID
            do {
                try saveQueueChange()
            } catch {
                log.error(error)
                return
            }
            schedule.reserved.insert(clientID)
            do {
                try uploader.upload(request, body: body, tag: tag, earliestBeginDate: earliestBeginDate)
            } catch {
                log.error(error)
                schedule.reserved.remove(clientID)
                schedule.notBefore[clientID] = now().addingTimeInterval(QueuedMessageSchedule.retryStep)
                message.uploadAttemptID = nil
                do {
                    try saveQueueChange()
                } catch {
                    log.error(error)
                }
            }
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
                record(.notSent(statusCode: nil, isFinal: true), for: message, clientID: clientID, sessionID: sessionID)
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

    /// Loads the conversation of the message again after a wait. Unlike an upload, which the system starts by itself, a
    /// load needs another `dispatch()`. A cancelled load gets none, because its background time is over; the next
    /// trigger, such as becoming active, starts it.
    func loadLater(clientID: UUID) {
        schedule.notBefore[clientID] = now().addingTimeInterval(QueuedMessageSchedule.retryStep)
        guard !Task.isCancelled else {
            return
        }
        Task { [weak self, sleep] in
            try? await sleep(.seconds(QueuedMessageSchedule.retryStep))
            await self?.dispatch()
        }
    }
}

// MARK: - Results

extension QueuedMessageServiceImpl {
    /// Stores what an attempt changed, and only then tells the user. Returns whether the change was saved.
    @discardableResult
    func record(_ result: QueuedMessageSendResult,
                for message: any QueuedMessage,
                clientID: UUID,
                sessionID: UUID,
                keepsAttempt: Bool = false) -> Bool {
        let hadFailedFinally = message.hasFailedFinally
        let route = message.route
        let text = message.text
        schedule.apply(result, to: message, clientID: clientID, now: now())
        if result == .sent {
            repository.delete(queuedMessage: message)
        } else if !keepsAttempt {
            message.uploadAttemptID = nil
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

    /// Stores a result once the message it belongs to can be read, or drops it once the message is known to be gone or
    /// to have moved on to a newer attempt. Returns whether it is settled.
    @discardableResult
    func settle(_ entry: UnrecordedResult) -> Bool {
        let clientID = entry.tag.clientID
        let message: (any QueuedMessage)?
        do {
            message = try queuedMessage(clientID: clientID)
        } catch {
            log.error(error)
            schedule.unrecorded[entry.tag.attemptID] = entry
            return false
        }
        guard let message else {
            schedule.reserved.remove(clientID)
            return true
        }
        // The result of an older attempt; the reservation belongs to the current one.
        guard message.uploadAttemptID == entry.tag.attemptID else {
            return true
        }
        let route = message.route
        let isRecorded = loginSession.performIfCurrent(entry.tag.sessionID) {
            record(entry.result, for: message, clientID: clientID, sessionID: entry.tag.sessionID, keepsAttempt: entry.keepsAttempt)
        }
        guard isRecorded != false else {
            schedule.unrecorded[entry.tag.attemptID] = entry
            return false
        }
        schedule.reserved.remove(clientID)
        if isRecorded == true, entry.result == .sent, route?.kind == .message {
            // Shows the sent message in an open conversation at once, like a message sent with `MessagesService`.
            NotificationCenter.default.postSentMessage(from: entry.body)
        }
        return true
    }
}

private extension QueuedMessageServiceImpl {
    func handleCompletion(tag: QueuedMessageUploadTag, outcome: QueuedMessageUploadOutcome) async {
        guard await prepare() else {
            // Kept until the queue can be read, so the message is never sent again meanwhile.
            schedule.reserved.insert(tag.clientID)
            schedule.unrecorded[tag.attemptID] = UnrecordedResult(tag: tag, result: QueuedMessageSendResult(outcome), keepsAttempt: false, body: outcome.body)
            return
        }
        schedule.awaitedAttempts.removeValue(forKey: tag.attemptID)
        let entry = UnrecordedResult(tag: tag, result: QueuedMessageSendResult(outcome), keepsAttempt: false, body: outcome.body)
        if settle(entry) {
            await dispatch()
        }
    }

    func recordUnrecorded() {
        let entries = schedule.unrecorded
        schedule.unrecorded.removeAll()
        entries.values.forEach { settle($0) }
    }
}
