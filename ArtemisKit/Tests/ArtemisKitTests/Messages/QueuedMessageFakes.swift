import Foundation
@testable import Messages

/// Counts what is asked of the queued message service without sending anything.
@MainActor
final class QueuedMessageServiceSpy: QueuedMessageService {
    private(set) var dispatches = 0
    private(set) var retries: [UUID] = []
    private(set) var endedSessions: [UUID] = []
    /// The message counts as pending until this many dispatches were asked for.
    var dispatchesUntilSent = 0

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
        dispatches < dispatchesUntilSent
    }
}

/// Records the attempts instead of sending them. A test ends them with the `finish` of the fixture.
@MainActor
final class QueuedMessageTransportFake: QueuedMessageTransport {
    struct Send {
        let body: Data
        let route: QueuedMessageRoute
        let sessionID: UUID
        fileprivate let end: AsyncStream<QueuedMessageAttempt>.Continuation

        var text: String {
            String(bytes: body, encoding: .utf8) ?? ""
        }
    }

    private(set) var sends: [Send] = []
    private(set) var cancellations = 0

    func send(_ body: Data, to route: QueuedMessageRoute, sessionID: UUID) -> Task<QueuedMessageAttempt, Never> {
        let (stream, end) = AsyncStream.makeStream(of: QueuedMessageAttempt.self)
        sends.append(Send(body: body, route: route, sessionID: sessionID, end: end))
        return Task {
            for await attempt in stream {
                return attempt
            }
            cancellations += 1
            return QueuedMessageAttempt(result: .uncertain)
        }
    }

    func end(_ send: Send, with attempt: QueuedMessageAttempt) {
        send.end.yield(attempt)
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
