import Foundation
@testable import Messages

/// Counts what is asked of the queued message service without sending anything.
@MainActor
final class QueuedMessageServiceSpy: QueuedMessageService {
    private(set) var dispatches = 0
    private(set) var retries: [UUID] = []
    private(set) var endedSessions: [UUID] = []
    var hasPending = false

    func dispatch() async {
        dispatches += 1
    }

    func retry(clientID: UUID) async {
        retries.append(clientID)
    }

    func sessionEnded(_ sessionID: UUID) {
        endedSessions.append(sessionID)
    }

    func hasPendingMessages() -> Bool {
        hasPending
    }
}

/// Records the uploads instead of handing them to a background session. A test finishes them with `finish`.
@MainActor
final class QueuedMessageUploaderFake: QueuedMessageUploading {
    struct Upload {
        let request: URLRequest
        let body: Data
        let tag: QueuedMessageUploadTag
        let earliestBeginDate: Date?
    }

    var onCompletion: (@MainActor (QueuedMessageUploadTag, QueuedMessageUploadOutcome) async -> Void)?
    var onEventsDelivered: (@MainActor () -> Void)?
    private(set) var uploads: [Upload] = []
    private(set) var cancelledSessions: [UUID] = []
    /// The uploads that an earlier launch left running.
    var pending: [QueuedMessageUploadTag] = []
    /// Holds `pendingUploads()` until the test releases it.
    var holdsPendingUploads = false
    private var heldPendingUploads: CheckedContinuation<Void, Never>?

    /// The attempts whose end the background session reported, also while it is still being handled.
    var receivedAttempts: Set<UUID> = []

    func hasReceivedCompletion(of attemptID: UUID) -> Bool {
        receivedAttempts.contains(attemptID)
    }

    func pendingUploads() async -> [QueuedMessageUploadTag] {
        if holdsPendingUploads {
            await withCheckedContinuation { heldPendingUploads = $0 }
        }
        return pending
    }

    func releasePendingUploads() {
        holdsPendingUploads = false
        heldPendingUploads?.resume()
        heldPendingUploads = nil
    }

    func upload(_ request: URLRequest, body: Data, tag: QueuedMessageUploadTag, earliestBeginDate: Date?) throws {
        uploads.append(Upload(request: request, body: body, tag: tag, earliestBeginDate: earliestBeginDate))
    }

    func cancelUploads(ofSession sessionID: UUID) {
        cancelledSessions.append(sessionID)
    }

    /// Ends `upload` with the given response, as the background session reports it.
    func finish(_ upload: Upload,
                statusCode: Int? = 201,
                body: String = #"{"id":1}"#,
                error: URLError? = nil,
                bytesSent: Int64 = 100,
                wasRedirected: Bool = false) async {
        await finish(tag: upload.tag, statusCode: statusCode, body: body, error: error, bytesSent: bytesSent, wasRedirected: wasRedirected)
    }

    func finish(tag: QueuedMessageUploadTag,
                statusCode: Int? = 201,
                body: String = #"{"id":1}"#,
                error: URLError? = nil,
                bytesSent: Int64 = 100,
                wasRedirected: Bool = false) async {
        receivedAttempts.insert(tag.attemptID)
        let outcome = QueuedMessageUploadOutcome(statusCode: statusCode,
                                                 body: Data(body.utf8),
                                                 error: error,
                                                 bytesSent: bytesSent,
                                                 wasRedirected: wasRedirected)
        await onCompletion?(tag, outcome)
    }
}

/// Records the failure notifications instead of showing them.
@MainActor
final class QueuedMessageNotifierFake: QueuedMessageFailureNotifying {
    struct Failure: Equatable {
        let text: String
        let route: QueuedMessageRoute
        let clientID: UUID
        let sessionID: UUID
    }

    private(set) var failures: [Failure] = []
    private(set) var removed: [UUID] = []

    func notifyFailure(of text: String, route: QueuedMessageRoute, clientID: UUID, sessionID: UUID) {
        failures.append(Failure(text: text, route: route, clientID: clientID, sessionID: sessionID))
    }

    func removeFailure(clientID: UUID) {
        removed.append(clientID)
    }
}
