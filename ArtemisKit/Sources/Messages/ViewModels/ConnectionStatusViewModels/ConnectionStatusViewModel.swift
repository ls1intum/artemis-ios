//
//  ConnectionStatusViewModel.swift
//  ArtemisKit
//

import APIClient
import Foundation
import Observation

/// Decides whether the screen shows that the websocket is connecting, or that its messages could not be reloaded
/// after a reconnect.
///
/// Short drops, such as the reconnect when the app returns to the foreground, are not shown: the bar appears only
/// after the connection has been missing for `delay` without interruption, and disappears as soon as it is back.
@MainActor
@Observable
final class ConnectionStatusViewModel {
    /// What the bar shows.
    enum Status {
        case hidden
        case connecting
        /// The reload after a reconnect failed; the bar offers a retry.
        case outdated
        /// The retry of a failed reload runs.
        case updating
    }

    private(set) var isConnecting = false

    private let connectionStates: @MainActor () -> AsyncStream<ArtemisStompConnectionState>
    private let delay: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    /// The running delay before the bar appears. `nil` while none runs.
    @ObservationIgnored private(set) var delayTask: Task<Void, Never>?

    init(
        connectionStates: @escaping @MainActor () -> AsyncStream<ArtemisStompConnectionState> = {
            SocketConnectionHandler.shared.connectionStates()
        },
        delay: Duration = .seconds(2),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.connectionStates = connectionStates
        self.delay = delay
        self.sleep = sleep
    }

    /// Follows the connection state until the calling task is cancelled.
    func listen() async {
        defer {
            delayTask?.cancel()
            delayTask = nil
        }
        for await state in connectionStates() {
            switch state {
            case .connected:
                delayTask?.cancel()
                delayTask = nil
                isConnecting = false
            case .connecting, .disconnected:
                // A change between connecting and disconnected is still the same outage, so its delay keeps running.
                guard delayTask == nil, !isConnecting else {
                    continue
                }
                delayTask = Task { [weak self, sleep, delay] in
                    do {
                        try await sleep(delay)
                    } catch {
                        // Cancelled because the connection came back or the screen went away.
                        return
                    }
                    // A sleep that ended just as the connection came back returns normally after the cancel. The bar
                    // would then stay, because the state is published only when it changes.
                    guard !Task.isCancelled else {
                        return
                    }
                    self?.delayElapsed()
                }
            }
        }
    }

    /// The bar's content for a screen whose messages have `dataStatus`; pass `nil` for a screen without messages. A
    /// missing connection comes first, because the messages are reloaded anyway once it is back.
    func status(for dataStatus: ConversationDataStatus?) -> Status {
        if isConnecting {
            return .connecting
        }
        switch dataStatus {
        case nil, .upToDate:
            return .hidden
        case .outdated:
            return .outdated
        case .updating:
            return .updating
        }
    }

    private func delayElapsed() {
        delayTask = nil
        isConnecting = true
    }
}
