import APIClient
import Common
import PushNotifications
import SharedModels
import UserNotifications
import UserStore
import XCTest
@testable import Messages

/// The action "Mark as read" of a message notification marks the conversation as read and then takes the conversation's
/// notifications away. They go away only after the server marked it, a transient failure is tried once more, and a
/// failed request brings the tapped notification back quietly, so the message stays visible. An action that outlives
/// its login changes nothing.
@MainActor
final class NotificationMarkAsReadTests: XCTestCase {

    private let userSession = UserSessionFactory.shared
    private var savedUser: Data?
    private var savedUsername: String?
    private var wasLoggedIn = false

    /// Every test starts logged in to account 1 without "remember me", so no username is stored.
    override func setUp() async throws {
        savedUser = UserDefaults.standard.data(forKey: "User")
        savedUsername = userSession.username
        wasLoggedIn = userSession.isLoggedIn
        userSession.saveUsername(username: nil)
        try logIn(accountId: 1)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedUser, forKey: "User")
        userSession.saveUsername(username: savedUsername)
        userSession.setUserLoggedIn(isLoggedIn: wasLoggedIn)
    }

    private func logIn(accountId: Int64) throws {
        let json = #"{"id":\#(accountId),"login":"user\#(accountId)","name":"U","firstName":"U","email":"u@example.com","langKey":"en"}"#
        userSession.user = try JSONDecoder().decode(Account.self, from: Data(json.utf8))
        userSession.setUserLoggedIn(isLoggedIn: true)
    }

    /// Logs out and in to another account without "remember me", the way the app does it.
    private func switchAccount() throws {
        userSession.setUserLoggedIn(isLoggedIn: false)
        try logIn(accountId: 2)
    }

    private func json(conversationId: Int) -> String {
        """
        {"author":"A","channel":"C","course":"K","userId":1,"courseId":3,"channelId":\(conversationId),"messageId":40,\
        "messageContent":"text","isReply":false}
        """
    }

    private func info(conversationId: Int) throws -> PushNotificationCommunicationInfo {
        try PushNotificationCommunicationInfo(with: Data(json(conversationId: conversationId).utf8))
    }

    private func request(_ identifier: String, conversationId: Int) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "C"
        content.sound = .default
        // The core modules keep this userInfo key internal; "communicationInfo" is the key they store the info under.
        content.userInfo = ["communicationInfo": Data(json(conversationId: conversationId).utf8)]
        return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }

    private func notifications() -> NotificationMuteActionTests.Notifications {
        NotificationMuteActionTests.Notifications(delivered: [
            request("tapped", conversationId: 462),
            request("earlier", conversationId: 462),
            request("other", conversationId: 7)
        ])
    }

    /// Marks conversation 462 as read from the notification "tapped", answered by `answers`, one per request.
    private func markAsRead(answers: [NetworkResponse],
                            notifications: NotificationMuteActionTests.Notifications,
                            session: NotificationActionSession? = nil) async throws -> (done: Bool, requests: Int) {
        var remaining = answers
        var requests = 0
        let done = await NotificationMessageResponseHandler.markAsRead(info: try info(conversationId: 462),
                                                                       request: request("tapped", conversationId: 462),
                                                                       notifications: notifications,
                                                                       retryDelay: .zero,
                                                                       session: session ?? NotificationActionSession(),
                                                                       markAsRead: {
            requests += 1
            return remaining.removeFirst()
        })
        return (done, requests)
    }

    private let forbidden = APIClientError.httpURLResponseError(statusCode: .forbidden, artemisError: nil)
    private let unavailable = APIClientError.networkError(error: URLError(.notConnectedToInternet))

    // MARK: The server marked the conversation

    func testMarkingAsReadRemovesTheNotificationsOfTheConversationOnly() async throws {
        let notifications = notifications()

        let result = try await markAsRead(answers: [.success], notifications: notifications)

        XCTAssertTrue(result.done)
        XCTAssertEqual(Set(notifications.removed), ["tapped", "earlier"])
        XCTAssertEqual(notifications.delivered.map(\.identifier), ["other"], "The notification of another conversation stays.")
    }

    // MARK: The server did not

    func testAFailedRequestBringsTheTappedNotificationBackQuietly() async throws {
        let notifications = notifications()

        let result = try await markAsRead(answers: [.failure(error: forbidden)], notifications: notifications)

        XCTAssertFalse(result.done)
        XCTAssertTrue(notifications.removed.isEmpty, "Nothing is read, so nothing may go away.")
        let restored = try XCTUnwrap(notifications.added.first)
        XCTAssertEqual(restored.identifier, "tapped")
        XCTAssertNil(restored.content.sound, "The notification comes back without sound.")
        XCTAssertEqual(restored.content.interruptionLevel, .passive)
    }

    func testAFailedRequestWithAnAnswerOfTheServerIsNotRepeated() async throws {
        let result = try await markAsRead(answers: [.failure(error: forbidden)], notifications: notifications())

        XCTAssertEqual(result.requests, 1)
    }

    func testATransientFailureIsTriedOnceMore() async throws {
        let notifications = notifications()

        let result = try await markAsRead(answers: [.failure(error: unavailable), .success], notifications: notifications)

        XCTAssertTrue(result.done)
        XCTAssertEqual(result.requests, 2)
        XCTAssertEqual(Set(notifications.removed), ["tapped", "earlier"])
    }

    func testTwoTransientFailuresBringTheNotificationBack() async throws {
        let notifications = notifications()

        let result = try await markAsRead(answers: [.failure(error: unavailable), .failure(error: unavailable)],
                                          notifications: notifications)

        XCTAssertFalse(result.done)
        XCTAssertEqual(result.requests, 2)
        XCTAssertEqual(notifications.added.map(\.identifier), ["tapped"])
        XCTAssertTrue(notifications.removed.isEmpty)
    }

    // MARK: The login ended

    func testAnActionOfAnEndedLoginSendsNothing() async throws {
        let session = NotificationActionSession()
        let notifications = notifications()
        try switchAccount()

        let result = try await markAsRead(answers: [], notifications: notifications, session: session)

        XCTAssertFalse(result.done)
        XCTAssertEqual(result.requests, 0, "The request would use the credentials of the next login.")
        XCTAssertTrue(notifications.removed.isEmpty)
        XCTAssertTrue(notifications.added.isEmpty)
    }

    func testAccountSwitchWhileTheServerAnswersRemovesNothing() async throws {
        let notifications = notifications()
        let gate = NotificationMuteActionTests.Gate()
        let session = NotificationActionSession()
        let info = try info(conversationId: 462)
        let tapped = request("tapped", conversationId: 462)
        let action = Task {
            await NotificationMessageResponseHandler.markAsRead(info: info,
                                                                request: tapped,
                                                                notifications: notifications,
                                                                retryDelay: .zero,
                                                                session: session,
                                                                markAsRead: {
                await gate.pass()
                return .success
            })
        }
        for _ in 0..<1000 where !gate.isHolding {
            await Task.yield()
        }
        XCTAssertTrue(gate.isHolding, "The request waits for the server.")

        try switchAccount()
        gate.open()
        let done = await action.value

        XCTAssertFalse(done)
        XCTAssertTrue(notifications.removed.isEmpty, "Notifications must not change for the next account.")
    }
}
