import Common
import Observation
import SharedModels
import SharedServices
import UserStore
import XCTest
@testable import ArtemisKit

/// The notifications of an account stayed in Notification Center after its logout, so the next person using the
/// device could read them.
@MainActor
final class RootViewModelLogoutTests: XCTestCase {
    func testLogoutRemovesTheNotificationsOfTheAccount() async {
        let session = SessionStub()
        let removals = Removals()
        let model = RootViewModel(
            userSession: session,
            accountService: AccountServiceStub(),
            removeNotifications: { removals.count += 1 }
        )

        session.isLoggedIn = false

        await waitUntil("notifications are removed") { removals.count == 1 }
        withExtendedLifetime(model) {}
    }
}

@MainActor
@Observable
private final class Removals {
    var count = 0
}

/// A logged-in session without a device configuration, so that the model requests no notification authorisation.
@Observable
private final class SessionStub: RootViewModelSession {
    var isLoggedIn = true
    let sessionID: UUID? = UUID()
    var user: Account?
    var notificationSetupError: UserFacingError?

    func setTokenExpired(expired: Bool) {}

    func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        nil
    }
}

/// Answers without a network; the account does not matter for the logout.
private struct AccountServiceStub: AccountService {
    func getAccount() async -> DataState<Account> {
        .loading
    }

    func updateLLMSelection(_ selection: AiSelectionDecision) async -> NetworkResponse {
        .notStarted
    }
}
