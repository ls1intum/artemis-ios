import Common
import SharedModels
import SharedServices
import XCTest
@testable import ArtemisKit

/// After the app was in the background, the websocket could wait up to 30 s for its next reconnect, so live updates
/// were missing right when the user looked at the app again.
@MainActor
final class RootViewModelForegroundTests: XCTestCase {
    func testBecomingActiveReconnectsTheWebsocket() throws {
        var reconnects = 0
        let model = RootViewModel(
            // Logged out, so that the model sends no request when it becomes active.
            userSession: try FakeRootSession(isLoggedIn: false, hasNotificationSetup: false),
            accountService: AccountServiceStub(),
            removeNotifications: {},
            reconnectWebsocket: { reconnects += 1 },
            sendQueuedMessages: {},
            removePastDueNotifications: {}
        )
        XCTAssertEqual(reconnects, 0)

        model.sceneDidBecomeActive()

        XCTAssertEqual(reconnects, 1)
    }

    /// A queued message whose next attempt is due was only sent at the next launch or event.
    func testBecomingActiveSendsQueuedMessages() throws {
        var dispatches = 0
        let model = RootViewModel(
            userSession: try FakeRootSession(isLoggedIn: false, hasNotificationSetup: false),
            accountService: AccountServiceStub(),
            removeNotifications: {},
            reconnectWebsocket: {},
            sendQueuedMessages: { dispatches += 1 },
            removePastDueNotifications: {}
        )

        model.sceneDidBecomeActive()

        XCTAssertEqual(dispatches, 1)
    }

    /// The notification of a released exercise stayed after its due date.
    func testBecomingActiveRemovesPastDueNotifications() throws {
        var removals = 0
        let model = RootViewModel(
            userSession: try FakeRootSession(isLoggedIn: false, hasNotificationSetup: false),
            accountService: AccountServiceStub(),
            removeNotifications: {},
            reconnectWebsocket: {},
            sendQueuedMessages: {},
            removePastDueNotifications: { removals += 1 }
        )

        model.sceneDidBecomeActive()

        XCTAssertEqual(removals, 1)
    }
}

/// Answers without a network.
private struct AccountServiceStub: AccountService {
    func getAccount() async -> DataState<Account> {
        .loading
    }

    func updateLLMSelection(_ selection: AiSelectionDecision) async -> NetworkResponse {
        .notStarted
    }
}
