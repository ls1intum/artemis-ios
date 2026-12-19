import Common
import Observation
import SharedModels
import SharedServices
import UserStore
import XCTest
@testable import ArtemisKit

/// After the app was in the background, the websocket could wait up to 30 s for its next reconnect, so live updates
/// were missing right when the user looked at the app again.
@MainActor
final class RootViewModelForegroundTests: XCTestCase {
    func testBecomingActiveReconnectsTheWebsocket() {
        var reconnects = 0
        let model = RootViewModel(
            userSession: SessionStub(),
            accountService: AccountServiceStub(),
            removeNotifications: {},
            reconnectWebsocket: { reconnects += 1 },
            sendQueuedMessages: {}
        )
        XCTAssertEqual(reconnects, 0)

        model.sceneDidBecomeActive()

        XCTAssertEqual(reconnects, 1)
    }

    /// A queued message whose next attempt is due was only sent at the next launch or event.
    func testBecomingActiveSendsQueuedMessages() {
        var dispatches = 0
        let model = RootViewModel(
            userSession: SessionStub(),
            accountService: AccountServiceStub(),
            removeNotifications: {},
            reconnectWebsocket: {},
            sendQueuedMessages: { dispatches += 1 }
        )

        model.sceneDidBecomeActive()

        XCTAssertEqual(dispatches, 1)
    }
}

/// A logged-out session, so that the model sends no request when it becomes active.
@Observable
private final class SessionStub: RootViewModelSession {
    var isLoggedIn = false
    var user: Account?
    var notificationSetupError: UserFacingError?

    func setTokenExpired(expired: Bool) {}

    func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        nil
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
