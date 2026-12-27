import Account
import Common
import Observation
import SharedModels
import SharedServices
import UserStore
import XCTest
@testable import ArtemisKit
@testable import Navigation

/// Test doubles shared by the tests of `RootViewModel`.

@MainActor
func makeDeeplinkHandler(server: URL?) -> (DeeplinkHandler, NavigationController) {
    let navigation = NavigationController()
    let handler = DeeplinkHandler(serverURL: { server })
    handler.setup(navigationController: navigation)
    return (handler, navigation)
}

@Observable
final class FakeRootSession: RootViewModelSession {
    var isLoggedIn: Bool {
        didSet {
            if isLoggedIn != oldValue {
                sessionID = isLoggedIn ? UUID() : nil
            }
        }
    }
    /// A new identifier for every login, like the real session.
    private(set) var sessionID: UUID?
    var user: Account?
    var notificationSetupError: UserFacingError?
    private var notificationConfiguration: NotificationDeviceConfiguration?

    init(isLoggedIn: Bool, hasNotificationSetup: Bool) throws {
        self.isLoggedIn = isLoggedIn
        self.sessionID = isLoggedIn ? UUID() : nil
        if hasNotificationSetup {
            try completeNotificationSetup()
        }
    }

    /// The configuration has no public initialiser. Skipped notifications keep the view model from asking for permission.
    func completeNotificationSetup() throws {
        let json = Data(#"{"institutionIdentifier": {"tum": {}}, "skippedNotifications": true}"#.utf8)
        notificationConfiguration = try JSONDecoder().decode(NotificationDeviceConfiguration.self, from: json)
    }

    /// The changes of the expiry, which only the handling of a 401 may make.
    private(set) var tokenExpiredChanges: [Bool] = []

    func setTokenExpired(expired: Bool) {
        tokenExpiredChanges.append(expired)
    }

    func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        notificationConfiguration
    }
}

/// Returns the account only when the test says so, so that the launch state can be observed. Every request waits for
/// its own `finish`.
actor SuspendedAccountService: AccountService {
    private var continuation: CheckedContinuation<DataState<Account>, Never>?
    private(set) var requestCount = 0
    private var answeredCount = 0

    func getAccount() async -> DataState<Account> {
        requestCount += 1
        let result = await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
        answeredCount += 1
        return result
    }

    func updateLLMSelection(_ selection: AiSelectionDecision) async -> NetworkResponse {
        .success
    }

    /// Answers the request that is waiting, after waiting a bounded time for the view model to send it.
    func finish(with result: DataState<Account>) async throws {
        for _ in 0..<1000 where continuation == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let continuation = try XCTUnwrap(continuation, "The view model must have asked for the account")
        self.continuation = nil
        continuation.resume(returning: result)
    }

    /// Returns once every answer has reached the code that asked, so that its reaction can be checked.
    func waitUntilAnswered() async {
        for _ in 0..<1000 where answeredCount < requestCount || continuation != nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Answers a request that a test left waiting, so that no task outlives the test.
    func release() {
        continuation?.resume(returning: .loading)
        continuation = nil
    }
}

/// Counts the sign-outs and lets the test decide when they finish.
@MainActor
final class SignOutCalls {
    var count = 0
    let gate = MainActorGate()
}

/// Suspends until the test opens it.
@MainActor
final class MainActorGate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else {
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

/// The sessions that the sign-out was asked to end.
@MainActor
final class SignedOutSessions {
    var ids: [UUID?] = []
}
