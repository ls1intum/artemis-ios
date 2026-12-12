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
    private let session = UserSessionFactory.shared
    private var wasLoggedIn = false

    override func setUp() async throws {
        try await super.setUp()
        wasLoggedIn = session.isLoggedIn
    }

    override func tearDown() async throws {
        session.setUserLoggedIn(isLoggedIn: wasLoggedIn)
        try await super.tearDown()
    }

    func testLogoutRemovesTheNotificationsOfTheAccount() async {
        session.setUserLoggedIn(isLoggedIn: true)
        let removals = Removals()
        let model = RootViewModel(accountService: AccountServiceStub(), removeNotifications: { removals.count += 1 })

        session.setUserLoggedIn(isLoggedIn: false)

        await waitUntil("notifications are removed") { removals.count == 1 }
        withExtendedLifetime(model) {}
    }
}

@MainActor
@Observable
private final class Removals {
    var count = 0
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
