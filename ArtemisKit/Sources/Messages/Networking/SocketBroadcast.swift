import Foundation
import os

/// Delivers every element to each stream that was requested before it was sent.
///
/// An `AsyncStream` has one reader, but several view models listen to the same websocket topics.
final class SocketBroadcast<Element: Sendable>: Sendable {
    private let continuations = OSAllocatedUnfairLock(initialState: [UUID: AsyncStream<Element>.Continuation]())

    /// The stream is registered when this method returns, so nothing sent afterwards is missed.
    /// It is removed again when the task that reads it ends or is cancelled.
    func stream() -> AsyncStream<Element> {
        let id = UUID()
        return AsyncStream { continuation in
            continuations.withLock { $0[id] = continuation }
            continuation.onTermination = { [continuations] _ in
                continuations.withLock { $0[id] = nil }
            }
        }
    }

    func send(_ element: Element) {
        // Yield outside of the lock, because a continuation can run its termination handler while it yields.
        let receivers = continuations.withLock { Array($0.values) }
        receivers.forEach { $0.yield(element) }
    }

    /// The number of streams that are still registered.
    var subscriberCount: Int {
        continuations.withLock { $0.count }
    }
}
