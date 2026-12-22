import Common
import Observation
import SharedModels
import SharedServices
import UserStore
import XCTest
@testable import ArtemisKit

/// Only the account service stores the loaded account, because only it knows whether the login that loaded it is still
/// the current one. A write after the request returned could give the account of an ended login to the next one.
@MainActor
final class RootViewModelAccountTests: XCTestCase {
    func testLoadedAccountIsLeftToTheAccountService() async throws {
        let session = SessionStub()
        let model = RootViewModel(userSession: session, accountService: LoadedAccountService(), removeNotifications: {})

        await waitUntil("the account is loaded") { !model.isLoading }

        XCTAssertNil(session.user, "Only the account service may store the account")
    }
}

/// A logged-in session without a device configuration, so that the model requests no notification authorisation. It
/// records an account stored in it.
@Observable
private final class SessionStub: RootViewModelSession {
    var isLoggedIn = true
    var user: Account?
    var notificationSetupError: UserFacingError?

    func setTokenExpired(expired: Bool) {}

    func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        nil
    }
}

private struct LoadedAccountService: AccountService {
    func getAccount() async -> DataState<Account> {
        .done(response: .mock)
    }

    func updateLLMSelection(_ selection: AiSelectionDecision) async -> NetworkResponse {
        .notStarted
    }
}
