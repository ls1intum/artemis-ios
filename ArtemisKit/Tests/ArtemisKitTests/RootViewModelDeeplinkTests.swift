import Common
import Observation
import SharedModels
import SharedServices
import UserStore
import XCTest
@testable import ArtemisKit
@testable import Navigation

/// Drives the readiness and logout wiring of `RootViewModel` with a controlled session and account service.
@MainActor
final class RootViewModelDeeplinkTests: XCTestCase {
    private let server = URL(string: "https://artemis.example.org")
    private let link = URL(string: "https://artemis.example.org/courses/3/communication?conversationId=275")

    func testLinkDuringLaunchOpensWhenTheAccountIsLoaded() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let accountService = SuspendedAccountService()
        let (handler, navigation) = makeHandler()
        let viewModel = RootViewModel(userSession: session, accountService: accountService, deeplinkHandler: handler)

        handler.receive(url: try XCTUnwrap(link))
        XCTAssertNil(navigation.selectedCourse, "The link waits while the launch screen is shown")

        try await accountService.finish(with: .done(response: .mock))
        await waitUntil("The launch finishes") { !viewModel.isLoading }

        XCTAssertTrue(viewModel.isContentReady)
        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 275)
    }

    func testLinkDuringNotificationSetupOpensWhenTheSetupIsDone() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: false)
        let accountService = SuspendedAccountService()
        let (handler, navigation) = makeHandler()
        let viewModel = RootViewModel(userSession: session, accountService: accountService, deeplinkHandler: handler)
        try await accountService.finish(with: .done(response: .mock))
        await waitUntil("The launch finishes") { !viewModel.isLoading }

        handler.receive(url: try XCTUnwrap(link))
        XCTAssertNil(navigation.selectedCourse, "The link waits while the notification setup is shown")
        try session.completeNotificationSetup()
        await waitUntil("The view model follows the notification setup") { viewModel.didSetupNotifications }

        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 275)
    }

    func testLinkDuringNotificationSetupIsForgottenAtLogout() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: false)
        let accountService = SuspendedAccountService()
        let (handler, _) = makeHandler()
        let viewModel = RootViewModel(userSession: session, accountService: accountService, deeplinkHandler: handler)
        try await accountService.finish(with: .done(response: .mock))
        await waitUntil("The launch finishes") { !viewModel.isLoading }
        handler.receive(url: try XCTUnwrap(link))
        XCTAssertNotNil(handler.pendingURL)

        // Logging in again would ask the server for its features, so the test checks the pending link instead.
        session.isLoggedIn = false
        await waitUntil("The view model follows the logout") { !viewModel.isLoggedIn }

        XCTAssertNil(handler.pendingURL, "A link of the ended session must not open in the next one")
    }

    func testLinkDuringLaunchIsForgottenAtLogoutBeforeTheAccountIsLoaded() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let accountService = SuspendedAccountService()
        let (handler, navigation) = makeHandler()
        let viewModel = RootViewModel(userSession: session, accountService: accountService, deeplinkHandler: handler)
        handler.receive(url: try XCTUnwrap(link))
        XCTAssertNotNil(handler.pendingURL)

        session.isLoggedIn = false
        // The handler is not observable, so the test gives the session update a bounded number of turns.
        for _ in 0..<100 where handler.pendingURL != nil {
            await Task.yield()
        }
        try await accountService.finish(with: .failure(error: UserFacingError(title: "Session expired")))
        await waitUntil("The launch finishes") { !viewModel.isLoading }

        XCTAssertNil(handler.pendingURL, "A link of the ended session must not open in the next one")
        XCTAssertNil(navigation.selectedCourse)
    }

    private func makeHandler() -> (DeeplinkHandler, NavigationController) {
        let navigation = NavigationController()
        let handler = DeeplinkHandler(serverURL: { [server] in server })
        handler.setup(navigationController: navigation)
        return (handler, navigation)
    }
}

@Observable
private final class FakeRootSession: RootViewModelSession {
    var isLoggedIn: Bool
    var user: Account?
    var notificationSetupError: UserFacingError?
    private var notificationConfiguration: NotificationDeviceConfiguration?

    init(isLoggedIn: Bool, hasNotificationSetup: Bool) throws {
        self.isLoggedIn = isLoggedIn
        if hasNotificationSetup {
            try completeNotificationSetup()
        }
    }

    /// The configuration has no public initialiser. Skipped notifications keep the view model from asking for permission.
    func completeNotificationSetup() throws {
        let json = Data(#"{"institutionIdentifier": {"tum": {}}, "skippedNotifications": true}"#.utf8)
        notificationConfiguration = try JSONDecoder().decode(NotificationDeviceConfiguration.self, from: json)
    }

    func setTokenExpired(expired: Bool) {}

    func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        notificationConfiguration
    }
}

/// Returns the account only when the test says so, so that the launch state can be observed.
private actor SuspendedAccountService: AccountService {
    private var continuation: CheckedContinuation<DataState<Account>, Never>?
    /// Fulfilled once the view model is waiting for the account, so `finish` does not depend on how fast it gets there.
    private let requested = XCTestExpectation(description: "The view model asks for the account")

    init() {
        requested.assertForOverFulfill = false
    }

    func getAccount() async -> DataState<Account> {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            requested.fulfill()
        }
    }

    func updateLLMSelection(_ selection: AiSelectionDecision) async -> NetworkResponse {
        .success
    }

    func finish(with result: DataState<Account>) async throws {
        await XCTWaiter().fulfillment(of: [requested], timeout: 10)
        let continuation = try XCTUnwrap(continuation, "The view model must have asked for the account")
        self.continuation = nil
        continuation.resume(returning: result)
    }
}
