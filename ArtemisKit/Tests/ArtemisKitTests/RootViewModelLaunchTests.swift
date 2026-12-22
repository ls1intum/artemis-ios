import Account
import Common
import Observation
import SharedModels
import SharedServices
import UserStore
import XCTest
@testable import ArtemisKit
@testable import Navigation

/// The server could not be reached at launch. With a stored account the screens show at once and the account is
/// checked in the background; without one the app showed the login although the user was logged in.
@MainActor
final class RootViewModelLaunchTests: XCTestCase {
    private let link = URL(string: "https://artemis.example.org/courses/3/communication?conversationId=275")
    private let offline = DataState<Account>.failure(error: UserFacingError(title: "The Internet connection appears to be offline."))
    private var accountService = SuspendedAccountService()

    override func setUp() async throws {
        try await super.setUp()
        accountService = SuspendedAccountService()
    }

    override func tearDown() async throws {
        await accountService.release()
        try await super.tearDown()
    }

    private func makeModel(session: FakeRootSession,
                           signOut: @escaping @MainActor (UUID?) async -> SignOutResult = { _ in .signedOut })
    -> (RootViewModel, DeeplinkHandler, NavigationController) {
        let (handler, navigation) = makeDeeplinkHandler(server: URL(string: "https://artemis.example.org"))
        let model = RootViewModel(userSession: session, accountService: accountService, deeplinkHandler: handler,
                                  removeNotifications: {}, signOut: signOut)
        return (model, handler, navigation)
    }

    func testStoredAccountShowsTheContentBeforeTheServerAnswers() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        session.user = .mock
        let (model, handler, navigation) = makeModel(session: session)

        XCTAssertEqual(model.launchState, .finished)
        XCTAssertTrue(model.isContentReady)
        handler.receive(url: try XCTUnwrap(link))
        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 275, "The link opens without waiting for the server")

        try await accountService.finish(with: offline)
        await accountService.waitUntilAnswered()

        XCTAssertNil(model.launchTask, "The check in the background does not hold the screens")
        XCTAssertEqual(model.launchState, .finished, "A failed check in the background keeps the content")
        XCTAssertTrue(model.isLoggedIn)
        XCTAssertEqual(session.tokenExpiredChanges, [])
    }

    func testMissingAccountAndUnreachableServerShowsTheFailureInsteadOfTheLogin() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let (model, handler, _) = makeModel(session: session)
        handler.receive(url: try XCTUnwrap(link))
        XCTAssertEqual(model.launchState, .checking)

        try await accountService.finish(with: offline)
        await waitUntil("The check fails") { model.launchState == .failed }

        XCTAssertFalse(model.isContentReady)
        XCTAssertNotNil(handler.pendingURL, "The link waits until the content can be shown")
        XCTAssertEqual(session.tokenExpiredChanges, [], "A network failure neither expires nor clears the expiry of the login")
    }

    func testRetryThatReachesTheServerShowsTheContent() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let (model, handler, navigation) = makeModel(session: session)
        handler.receive(url: try XCTUnwrap(link))
        try await accountService.finish(with: offline)
        await waitUntil("The check fails") { model.launchState == .failed }

        model.retryAccountCheck()
        model.retryAccountCheck()
        XCTAssertEqual(model.launchState, .checking)
        session.user = .mock
        try await accountService.finish(with: .done(response: .mock))
        await waitUntil("The launch finishes") { model.launchState == .finished }

        XCTAssertTrue(model.isContentReady)
        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 275)
        let requests = await accountService.requestCount
        XCTAssertEqual(requests, 2, "A second tap while the check runs starts no second check")
    }

    func testRetryThatFailsAgainShowsTheFailureAgain() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let (model, _, _) = makeModel(session: session)
        try await accountService.finish(with: offline)
        await waitUntil("The check fails") { model.launchState == .failed }

        model.retryAccountCheck()
        try await accountService.finish(with: offline)
        await waitUntil("The check fails again") { model.launchState == .failed }

        XCTAssertFalse(model.isContentReady)
    }

    func testAccountWithoutNotificationSetupShowsTheSetupBeforeTheContent() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: false)
        let (model, _, _) = makeModel(session: session)
        try await accountService.finish(with: offline)
        await waitUntil("The check fails") { model.launchState == .failed }

        model.retryAccountCheck()
        session.user = .mock
        try await accountService.finish(with: .done(response: .mock))
        await waitUntil("The launch finishes") { model.launchState == .finished }

        XCTAssertFalse(model.isContentReady, "The notification setup comes first")
    }

    func testLogoutDuringTheRetryKeepsTheLoginWhenTheCheckFailsLate() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let (model, handler, _) = makeModel(session: session)
        handler.receive(url: try XCTUnwrap(link))
        try await accountService.finish(with: offline)
        await waitUntil("The check fails") { model.launchState == .failed }
        model.retryAccountCheck()

        session.isLoggedIn = false
        await waitUntil("The login follows the logout") { model.launchState == .finished && !model.isLoggedIn }
        try await accountService.finish(with: offline)
        await model.launchTask?.value

        XCTAssertEqual(model.launchState, .finished, "The late failure must not cover the login")
        XCTAssertNil(handler.pendingURL)
    }

    func testSignOutFromTheFailureShowsTheLogin() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let signOuts = SignOutCalls()
        let (model, handler, _) = makeModel(session: session) { _ in
            signOuts.count += 1
            await signOuts.gate.wait()
            session.isLoggedIn = false
            return .signedOut
        }
        handler.receive(url: try XCTUnwrap(link))
        try await accountService.finish(with: offline)
        await waitUntil("The check fails") { model.launchState == .failed }

        model.signOut()
        model.signOut()
        XCTAssertEqual(model.launchState, .signingOut)
        model.retryAccountCheck()
        XCTAssertEqual(model.launchState, .signingOut, "No check starts while signing out")
        signOuts.gate.open()
        await waitUntil("The login follows the sign-out") { model.launchState == .finished && !model.isLoggedIn }

        XCTAssertEqual(signOuts.count, 1, "A second tap starts no second sign-out")
        XCTAssertNil(handler.pendingURL, "A link of the ended session must not open in the next one")
    }

    func testFailedSignOutShowsItsError() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let (model, _, _) = makeModel(session: session) { _ in
            .failed(UserFacingError(title: "The device could not be deregistered."))
        }
        try await accountService.finish(with: offline)
        await waitUntil("The check fails") { model.launchState == .failed }

        model.signOut()
        await waitUntil("The failure is shown again") { model.launchState == .failed && model.signOutError != nil }

        XCTAssertEqual(model.signOutError?.title, "The device could not be deregistered.")
        XCTAssertTrue(model.isLoggedIn || session.isLoggedIn, "The login is kept")
    }

    func testSignOutEndsTheLoginOfTheTapEvenWhenAnotherBeganBeforeItRuns() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let signedOutSessions = SignedOutSessions()
        let (model, _, _) = makeModel(session: session) { sessionID in
            signedOutSessions.ids.append(sessionID)
            return .failed(UserFacingError(title: "The device could not be deregistered."))
        }
        try await accountService.finish(with: offline)
        await waitUntil("The check fails") { model.launchState == .failed }
        let tappedSession = session.sessionID

        model.signOut()
        session.isLoggedIn = false
        session.user = .mock
        session.isLoggedIn = true
        await model.launchTask?.value

        XCTAssertEqual(signedOutSessions.ids, [tappedSession], "The sign-out never reaches the next login")
        XCTAssertNotEqual(session.sessionID, tappedSession)
        XCTAssertEqual(model.launchState, .finished, "The failed sign-out of the earlier login must not cover the next")
        XCTAssertTrue(model.isLoggedIn)
        XCTAssertNil(model.signOutError)
    }

    func testLateCheckOfAnEndedLoginDoesNotShowTheFailureOverTheNext() async throws {
        let session = try FakeRootSession(isLoggedIn: true, hasNotificationSetup: true)
        let (model, _, _) = makeModel(session: session)
        XCTAssertEqual(model.launchState, .checking)

        session.isLoggedIn = false
        session.user = .mock
        session.isLoggedIn = true
        try await accountService.finish(with: offline)
        await model.launchTask?.value

        XCTAssertEqual(model.launchState, .finished, "The next login has its account, so its screens follow")
        XCTAssertTrue(model.isLoggedIn)
    }
}
