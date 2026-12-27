//
//  StompReconnects.swift
//  ArtemisKit
//

import APIClient

/// The connects of `events` that follow a disconnect.
///
/// Updates sent while the websocket was down never arrive, so whatever a screen shows has to be loaded again after a
/// reconnect. The first connect is no reconnect, because a screen loads its data when it appears.
struct StompReconnects: AsyncSequence {
    typealias Element = Void
    typealias Failure = Never

    let events: AsyncStream<ArtemisStompConnectionEvent>

    struct AsyncIterator: AsyncIteratorProtocol {
        var events: AsyncStream<ArtemisStompConnectionEvent>.AsyncIterator
        var hasLostConnection = false

        mutating func next(isolation actor: isolated (any Actor)?) async -> Void? {
            while let event = await events.next(isolation: actor) {
                switch event {
                case .disconnected:
                    hasLostConnection = true
                case .connected where hasLostConnection:
                    hasLostConnection = false
                    return ()
                case .connected:
                    continue
                }
            }
            return nil
        }

        mutating func next() async -> Void? {
            await next(isolation: nil)
        }
    }

    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(events: events.makeAsyncIterator())
    }
}
