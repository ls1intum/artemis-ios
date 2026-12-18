import APIClient
import Common
import Notifications
import UserNotifications
@testable import Messages

/// The notification store and the server of the mute tests, whose answers the tests control.
extension NotificationMuteActionTests {
    /// Holds the notification store's calls until the test opens it.
    @MainActor
    final class Gate {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private var isOpen = false

        var isHolding: Bool {
            !waiting.isEmpty
        }

        func pass() async {
            if !isOpen {
                await withCheckedContinuation { waiting.append($0) }
            }
        }

        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    /// `@unchecked Sendable` because the tests read and change it on the main actor only, one step after the other.
    final class Notifications: DeliveredNotifications, @unchecked Sendable {
        var delivered: [UNNotificationRequest]
        var removed: [String] = []
        var added: [UNNotificationRequest] = []
        var badges: [Int] = []
        var gate: Gate?

        init(delivered: [UNNotificationRequest]) {
            self.delivered = delivered
        }

        func deliveredRequests() async -> [UNNotificationRequest] {
            await gate?.pass()
            return delivered
        }

        func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
            removed += identifiers
            delivered.removeAll { identifiers.contains($0.identifier) }
        }

        func setBadgeCount(_ newBadgeCount: Int) async throws {
            badges.append(newBadgeCount)
        }

        func add(_ request: UNNotificationRequest) async throws {
            await gate?.pass()
            added.append(request)
            delivered.removeAll { $0.identifier == request.identifier }
            delivered.append(request)
        }
    }

    /// Answers each mute request when the test says so.
    @MainActor
    final class Server {
        private var waiting: [CheckedContinuation<NetworkResponse, Never>] = []
        private var laterAnswer: NetworkResponse?
        private(set) var requests = 0

        func mute() async -> NetworkResponse {
            requests += 1
            if let laterAnswer {
                return laterAnswer
            }
            return await withCheckedContinuation { waiting.append($0) }
        }

        func answer(_ response: NetworkResponse) {
            waiting.removeFirst().resume(returning: response)
        }

        /// Answers the requests still waiting and every later one at once, so that a test which expects no further
        /// request fails instead of waiting forever.
        func answerRemaining(_ response: NetworkResponse) {
            laterAnswer = response
            while !waiting.isEmpty {
                answer(response)
            }
        }
    }
}
