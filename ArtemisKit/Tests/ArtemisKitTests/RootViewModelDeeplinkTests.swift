import Account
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

        session.user = .mock
        try await accountService.finish(with: .done(response: .mock))
        await waitUntil("The launch finishes") { viewModel.launchState == .finished }

        XCTAssertTrue(viewModel.isContentReady)
        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 275)
    }

    func testLinkDuringNotificationSetupOpensWhenTheSetupIsDone() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: false)
        let accountService = SuspendedAccountService()
        let (handler, navigation) = makeHandler()
        let viewModel = RootViewModel(userSession: session, accountService: accountService, deeplinkHandler: handler)
        session.user = .mock
        try await accountService.finish(with: .done(response: .mock))
        await waitUntil("The launch finishes") { viewModel.launchState == .finished }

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
        session.user = .mock
        try await accountService.finish(with: .done(response: .mock))
        await waitUntil("The launch finishes") { viewModel.launchState == .finished }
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
        XCTAssertEqual(viewModel.launchState, .finished, "The login screen follows the logout at once")
        try await accountService.finish(with: .failure(error: UserFacingError(title: "Session expired")))
        await viewModel.launchTask?.value

        XCTAssertNil(handler.pendingURL, "A link of the ended session must not open in the next one")
        XCTAssertNil(navigation.selectedCourse)
        XCTAssertEqual(viewModel.launchState, .finished, "The late answer must not bring the launch screen back")
    }

    private func makeHandler() -> (DeeplinkHandler, NavigationController) {
        makeDeeplinkHandler(server: server)
    }
}
