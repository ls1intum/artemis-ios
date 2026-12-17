//
//  QueuedMessageUploadDelegate.swift
//  ArtemisKit
//

import Common
import Foundation
import SwiftyBeaver
import Synchronization

/// Collects the responses of the background uploads and hands each finished upload to the main actor. The system's
/// handler for the events of a background launch is called only after every finished upload was handled, so the app is
/// not suspended while it still records a result, or after 20 s at the latest.
final class QueuedMessageUploadDelegate: NSObject, URLSessionDataDelegate, Sendable {
    typealias Completion = @Sendable (QueuedMessageUploadTag, QueuedMessageUploadOutcome) async -> Void

    private struct State {
        var bodies: [Int: Data] = [:]
        var redirectCounts: [Int: Int] = [:]
        /// The attempts whose end the system reported in this launch, marked before the main actor handles them.
        var receivedAttempts: Set<UUID> = []
        var completion: Completion?
        var eventsDelivered: (@Sendable () async -> Void)?
        var systemCompletionHandler: (@MainActor @Sendable () -> Void)?
        var completionsInProgress = 0
        var areEventsDelivered = false
        /// Counts the deliveries of events, so that the time limit of one never ends a later one.
        var delivery = 0
    }

    private static let maximumDrainDuration = Duration.seconds(20)
    private let state = Mutex(State())

    func setRecipient(completion: @escaping Completion, eventsDelivered: @escaping @Sendable () async -> Void) {
        state.withLock {
            $0.completion = completion
            $0.eventsDelivered = eventsDelivered
        }
    }

    func setSystemCompletionHandler(_ handler: @escaping @MainActor @Sendable () -> Void) {
        state.withLock {
            $0.systemCompletionHandler = handler
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        state.withLock {
            $0.bodies[dataTask.taskIdentifier, default: Data()].append(data)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        state.withLock {
            $0.redirectCounts[task.taskIdentifier] = metrics.redirectCount
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let tag = Self.tag(of: task)
        let (body, redirectCount, completion) = state.withLock { state in
            state.completionsInProgress += 1
            if let tag {
                state.receivedAttempts.insert(tag.attemptID)
            }
            return (state.bodies.removeValue(forKey: task.taskIdentifier) ?? Data(),
                    state.redirectCounts.removeValue(forKey: task.taskIdentifier),
                    state.completion)
        }
        guard let tag else {
            log.error("An upload without a tag finished")
            finishCompletion()
            return
        }
        if let file = try? Self.bodyFile(of: tag) {
            // The file is only needed while the upload runs; one that stays is removed with the caches.
            try? FileManager.default.removeItem(at: file)
        }
        let outcome = QueuedMessageUploadOutcome(
            statusCode: (task.response as? HTTPURLResponse)?.statusCode,
            body: body,
            error: error as? URLError ?? error.map { _ in URLError(.unknown) },
            bytesSent: task.countOfBytesSent,
            // The metrics also see a redirect back to the original URL; without them only the final URL tells.
            wasRedirected: redirectCount.map { $0 > 0 } ?? (task.currentRequest?.url != task.originalRequest?.url))
        if outcome.wasRedirected {
            log.error("An upload of a queued message was redirected")
        }
        Task {
            await completion?(tag, outcome)
            finishCompletion()
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let (isDrained, delivery) = state.withLock { state in
            state.areEventsDelivered = true
            state.delivery += 1
            return (state.completionsInProgress == 0, state.delivery)
        }
        if isDrained {
            callSystemCompletionHandler()
        } else {
            Task {
                try? await Task.sleep(for: Self.maximumDrainDuration)
                // Called at the latest now, also if the sleep was cancelled, so the system can suspend the app.
                callSystemCompletionHandler(ofDelivery: delivery)
            }
        }
    }

    /// Whether the system reported the end of the upload `attemptID` in this launch, also if it is still being handled.
    func hasReceived(attemptID: UUID) -> Bool {
        state.withLock {
            $0.receivedAttempts.contains(attemptID)
        }
    }

    private func finishCompletion() {
        let isDrained = state.withLock { state in
            state.completionsInProgress -= 1
            return state.completionsInProgress == 0 && state.areEventsDelivered
        }
        if isDrained {
            callSystemCompletionHandler()
        }
    }

    /// Calls the handler of the system exactly once per delivery of events; with `delivery`, only if that delivery is
    /// still the current one.
    private func callSystemCompletionHandler(ofDelivery delivery: Int? = nil) {
        let (handler, eventsDelivered) = state.withLock { state in
            guard state.areEventsDelivered, delivery.map({ $0 == state.delivery }) ?? true else {
                return ((@MainActor @Sendable () -> Void)?.none, (@Sendable () async -> Void)?.none)
            }
            state.areEventsDelivered = false
            let handler = state.systemCompletionHandler
            state.systemCompletionHandler = nil
            return (handler, state.eventsDelivered)
        }
        guard handler != nil || eventsDelivered != nil else {
            return
        }
        Task { @MainActor in
            await eventsDelivered?()
            handler?()
        }
    }

    static func tag(of task: URLSessionTask) -> QueuedMessageUploadTag? {
        guard let description = task.taskDescription else {
            return nil
        }
        // A task without a readable tag was not created by this uploader.
        return try? JSONDecoder().decode(QueuedMessageUploadTag.self, from: Data(description.utf8))
    }

    static func bodyFile(of tag: QueuedMessageUploadTag) throws -> URL {
        try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "QueuedMessageUploads", directoryHint: .isDirectory)
            .appending(path: "\(tag.attemptID.uuidString).json")
    }
}
