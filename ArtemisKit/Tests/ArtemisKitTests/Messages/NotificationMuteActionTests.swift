import APIClient
import Common
import PushNotifications
import SharedModels
import UserNotifications
import UserStore
import XCTest
@testable import Messages

/// Muting from a notification ignored the server's answer and always removed the channel's notifications, so a failed
/// mute looked like a successful one. Notifications go away only after the server muted the channel, a transient
/// failure is tried once more, and a failed mute brings the tapped notification back quietly. A mute that outlives its
/// login changes nothing, and mutes of one channel at the same time share one outcome.
@MainActor
final class NotificationMuteActionTests: XCTestCase {

    private let userSession = UserSessionFactory.shared
    /// The mutes in progress of this test, so that no test depends on another one.
    private let mutes = NotificationMessageResponseHandler.ChannelMutes()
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

    private func json(channelId: Int) -> String {
        """
        {"author":"A","channel":"C","course":"K","userId":1,"courseId":3,"channelId":\(channelId),"messageId":40,\
        "messageContent":"text","isReply":false}
        """
    }

    private func info(channelId: Int) throws -> PushNotificationCommunicationInfo {
        try PushNotificationCommunicationInfo(with: Data(json(channelId: channelId).utf8))
    }

    private func request(_ identifier: String, channelId: Int) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "C"
        content.sound = .default
        // The core modules keep this userInfo key internal; "communicationInfo" is the key they store the info under.
        content.userInfo = ["communicationInfo": Data(json(channelId: channelId).utf8)]
        return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }

    /// Mutes channel 462 from the notification "tapped" with the given server answers, one per request.
    private func mute(answers: [NetworkResponse],
                      notifications: Notifications) async throws -> (muted: Bool, requests: Int) {
        var remaining = answers
        var requests = 0
        let muted = await NotificationMessageResponseHandler.muteChannel(info: try info(channelId: 462),
                                                                         request: request("tapped", channelId: 462),
                                                                         notifications: notifications,
                                                                         channelMutes: mutes,
                                                                         retryDelay: .zero,
                                                                         session: NotificationActionSession(),
                                                                         mute: {
            requests += 1
            return remaining.removeFirst()
        })
        return (muted, requests)
    }

    /// Starts muting channel 462 from the notification `tapped`, answered by `server`, in the login `session` or else
    /// in the current one.
    private func startMute(tapped: String,
                           server: Server,
                           notifications: Notifications,
                           session: NotificationActionSession? = nil) throws -> Task<Bool, Never> {
        let session = session ?? NotificationActionSession()
        let info = try info(channelId: 462)
        let request = request(tapped, channelId: 462)
        return Task {
            await NotificationMessageResponseHandler.muteChannel(info: info,
                                                                 request: request,
                                                                 notifications: notifications,
                                                                 channelMutes: mutes,
                                                                 retryDelay: .zero,
                                                                 session: session,
                                                                 mute: server.mute)
        }
    }

    /// Waits until `condition` holds, giving the started mutes a bounded number of turns on the main actor.
    private func waitUntil(_ description: String, _ condition: () -> Bool) async {
        for _ in 0..<1000 where !condition() {
            await Task.yield()
        }
        XCTAssertTrue(condition(), description)
    }

    private func actionsSharingTheMute() -> Int {
        mutes.running[.init(courseId: 3, channelId: 462)]?.mute.tapped.count ?? 0
    }

    private func deliveredOfTwoChannels() -> Notifications {
        Notifications(delivered: [request("tapped", channelId: 462),
                                  request("same channel", channelId: 462),
                                  request("other channel", channelId: 275)])
    }

    func testSuccessfulMuteRemovesOnlyTheNotificationsOfThatChannel() async throws {
        let notifications = deliveredOfTwoChannels()

        let result = try await mute(answers: [.success], notifications: notifications)

        XCTAssertTrue(result.muted)
        XCTAssertEqual(result.requests, 1)
        XCTAssertEqual(notifications.removed, ["tapped", "same channel"])
        XCTAssertTrue(notifications.added.isEmpty)
        XCTAssertEqual(notifications.badges, [1])
    }

    func testRejectedMuteKeepsTheNotificationsAndRestoresTheTappedOneQuietly() async throws {
        let notifications = deliveredOfTwoChannels()
        let forbidden = APIClientError.httpURLResponseError(statusCode: .forbidden, artemisError: nil)

        let result = try await mute(answers: [.failure(error: forbidden)], notifications: notifications)

        XCTAssertFalse(result.muted)
        XCTAssertEqual(result.requests, 1)
        XCTAssertTrue(notifications.removed.isEmpty)
        XCTAssertEqual(notifications.added.map(\.identifier), ["tapped"])
        XCTAssertNil(notifications.added.first?.content.sound)
        XCTAssertEqual(notifications.added.first?.content.interruptionLevel, .passive)
        XCTAssertEqual(notifications.added.first?.content.title, "C")
        // The tapped notification is still listed, so it counts once with the other two.
        XCTAssertEqual(notifications.added.first?.content.badge, 3)
    }

    func testNetworkFailureIsTriedOnceMore() async throws {
        let notifications = deliveredOfTwoChannels()
        let offline = APIClientError.networkError(error: URLError(.notConnectedToInternet))

        let result = try await mute(answers: [.failure(error: offline), .success], notifications: notifications)

        XCTAssertTrue(result.muted)
        XCTAssertEqual(result.requests, 2)
        XCTAssertEqual(notifications.removed, ["tapped", "same channel"])
    }

    func testSecondTransientFailureGivesUp() async throws {
        let notifications = deliveredOfTwoChannels()
        let offline = APIClientError.networkError(error: URLError(.notConnectedToInternet))

        let result = try await mute(answers: [.failure(error: offline), .failure(error: offline)], notifications: notifications)

        XCTAssertFalse(result.muted)
        XCTAssertEqual(result.requests, 2)
        XCTAssertTrue(notifications.removed.isEmpty)
        XCTAssertEqual(notifications.added.map(\.identifier), ["tapped"])
    }

    func testTransientErrors() {
        func jhipster(status: Int?) -> APIClientError {
            var error = UserFacingError(title: "error")
            error.status = status
            return .jhipsterError(error: error)
        }
        XCTAssertTrue(NotificationMessageResponseHandler.isTransient(APIClientError.networkError(error: URLError(.timedOut))))
        XCTAssertTrue(NotificationMessageResponseHandler.isTransient(APIClientError.httpURLResponseError(statusCode: nil, artemisError: nil)))
        XCTAssertTrue(NotificationMessageResponseHandler.isTransient(
            APIClientError.httpURLResponseError(statusCode: .internalServerError, artemisError: nil)))
        XCTAssertTrue(NotificationMessageResponseHandler.isTransient(jhipster(status: 408)))
        XCTAssertTrue(NotificationMessageResponseHandler.isTransient(jhipster(status: 429)))
        XCTAssertTrue(NotificationMessageResponseHandler.isTransient(jhipster(status: 503)))
        XCTAssertFalse(NotificationMessageResponseHandler.isTransient(jhipster(status: 403)))
        XCTAssertFalse(NotificationMessageResponseHandler.isTransient(jhipster(status: nil)))
        XCTAssertFalse(NotificationMessageResponseHandler.isTransient(
            APIClientError.httpURLResponseError(statusCode: .forbidden, artemisError: nil)))
    }

    func testSessionChangeWhileMutingStopsTheRetryAndKeepsTheNotifications() async throws {
        let notifications = deliveredOfTwoChannels()
        let server = Server()
        let mute = try startMute(tapped: "tapped", server: server, notifications: notifications)
        await waitUntil("the mute is sent") { server.requests == 1 }

        try switchAccount()
        server.answerRemaining(.failure(error: APIClientError.networkError(error: URLError(.notConnectedToInternet))))
        let muted = await mute.value

        XCTAssertFalse(muted)
        XCTAssertEqual(server.requests, 1, "A mute of an ended session must not be sent again with the next session.")
        XCTAssertTrue(notifications.added.isEmpty, "A notification of an ended session must not come back.")
        XCTAssertTrue(notifications.removed.isEmpty)
    }

    func testSessionChangeBeforeTheMuteSucceededLeavesTheNotificationsAlone() async throws {
        let notifications = deliveredOfTwoChannels()
        let server = Server()
        let mute = try startMute(tapped: "tapped", server: server, notifications: notifications)
        await waitUntil("the mute is sent") { server.requests == 1 }

        try switchAccount()
        server.answer(.success)
        _ = await mute.value

        XCTAssertTrue(notifications.removed.isEmpty, "Notifications must not change for the next session.")
        XCTAssertTrue(notifications.added.isEmpty)
    }

    func testMuteThatJoinsASuccessfulMuteRestoresNothing() async throws {
        let notifications = deliveredOfTwoChannels()
        let server = Server()
        let first = try startMute(tapped: "tapped", server: server, notifications: notifications)
        await waitUntil("the first mute is sent") { server.requests == 1 }
        let second = try startMute(tapped: "same channel", server: server, notifications: notifications)
        await waitUntil("the second mute joins the first") { self.actionsSharingTheMute() == 2 }

        server.answer(.success)
        let firstMuted = await first.value
        server.answerRemaining(.success)
        let secondMuted = await second.value

        XCTAssertTrue(firstMuted)
        XCTAssertTrue(secondMuted)
        XCTAssertEqual(server.requests, 1)
        XCTAssertTrue(notifications.added.isEmpty, "No notification may come back after the channel was muted.")
        XCTAssertEqual(notifications.delivered.map(\.identifier), ["other channel"])
    }

    func testFailedMuteRestoresEveryJoinedNotificationAndALaterMuteRemovesThem() async throws {
        let notifications = deliveredOfTwoChannels()
        let server = Server()
        let first = try startMute(tapped: "tapped", server: server, notifications: notifications)
        await waitUntil("the first mute is sent") { server.requests == 1 }
        let second = try startMute(tapped: "same channel", server: server, notifications: notifications)
        await waitUntil("the second mute joins the first") { self.actionsSharingTheMute() == 2 }

        let forbidden = APIClientError.httpURLResponseError(statusCode: .forbidden, artemisError: nil)
        server.answer(.failure(error: forbidden))
        let firstMuted = await first.value
        server.answerRemaining(.failure(error: forbidden))
        let secondMuted = await second.value
        XCTAssertFalse(firstMuted)
        XCTAssertFalse(secondMuted)
        XCTAssertEqual(notifications.added.map(\.identifier), ["tapped", "same channel"])

        let laterServer = Server()
        let third = try startMute(tapped: "tapped", server: laterServer, notifications: notifications)
        await waitUntil("the third mute is sent") { laterServer.requests == 1 }
        laterServer.answer(.success)
        let thirdMuted = await third.value

        XCTAssertTrue(thirdMuted)
        XCTAssertEqual(notifications.delivered.map(\.identifier), ["other channel"])
    }

    func testRestoredNotificationOnlyGoesToNotificationCenterInTheForeground() async throws {
        let notifications = deliveredOfTwoChannels()
        let forbidden = APIClientError.httpURLResponseError(statusCode: .forbidden, artemisError: nil)

        _ = try await mute(answers: [.failure(error: forbidden)], notifications: notifications)

        let restored = try XCTUnwrap(notifications.added.first)
        XCTAssertEqual(NotificationMessageResponseHandler.foregroundPresentation(of: restored), [.list])
        XCTAssertEqual(NotificationMessageResponseHandler.foregroundPresentation(of: request("new", channelId: 462)),
                       [.banner, .badge, .sound])
    }
    func testSessionOfAnAccountWithoutRememberMeEndsWhenAnotherAccountLogsIn() throws {
        let session = NotificationActionSession()
        XCTAssertNil(userSession.username, "Without remember me, the username does not tell the accounts apart.")
        XCTAssertTrue(session.isCurrent)

        try switchAccount()

        XCTAssertFalse(session.isCurrent)
        XCTAssertTrue(NotificationActionSession().isCurrent)
    }

    func testSessionEndsWhenTheSameAccountLogsInAgain() throws {
        let session = NotificationActionSession()

        userSession.setUserLoggedIn(isLoggedIn: false)
        try logIn(accountId: 1)

        XCTAssertFalse(session.isCurrent)
    }

    func testAccountSwitchBeforeTheMuteStartsSendsNothing() async throws {
        let notifications = deliveredOfTwoChannels()
        let server = Server()
        let session = NotificationActionSession()
        try switchAccount()
        server.answerRemaining(.success)

        let muted = try await startMute(tapped: "tapped", server: server, notifications: notifications, session: session).value

        XCTAssertFalse(muted)
        XCTAssertEqual(server.requests, 0, "The mute must not be sent with the credentials of the next account.")
        XCTAssertTrue(notifications.added.isEmpty)
        XCTAssertTrue(notifications.removed.isEmpty)
    }

    func testAccountSwitchWhileTheDeliveredNotificationsAreReadRemovesNothing() async throws {
        let notifications = deliveredOfTwoChannels()
        let gate = Gate()
        notifications.gate = gate
        let server = Server()
        let mute = try startMute(tapped: "tapped", server: server, notifications: notifications)
        await waitUntil("the mute is sent") { server.requests == 1 }
        server.answer(.success)
        await waitUntil("the delivered notifications are read") { gate.isHolding }

        try switchAccount()
        gate.open()
        _ = await mute.value

        XCTAssertTrue(notifications.removed.isEmpty, "Notifications must not change for the next account.")
    }

    func testAccountSwitchWhileANotificationIsRestoredStopsRestoring() async throws {
        let notifications = deliveredOfTwoChannels()
        let gate = Gate()
        notifications.gate = gate
        let server = Server()
        let first = try startMute(tapped: "tapped", server: server, notifications: notifications)
        await waitUntil("the first mute is sent") { server.requests == 1 }
        let second = try startMute(tapped: "same channel", server: server, notifications: notifications)
        await waitUntil("the second mute joins the first") { self.actionsSharingTheMute() == 2 }
        let forbidden = APIClientError.httpURLResponseError(statusCode: .forbidden, artemisError: nil)
        server.answer(.failure(error: forbidden))
        await waitUntil("the first notification is restored") { gate.isHolding }

        try switchAccount()
        gate.open()
        _ = await first.value
        server.answerRemaining(.failure(error: forbidden))
        _ = await second.value

        XCTAssertEqual(notifications.added.map(\.identifier), ["tapped"], "Nothing may be restored after the login ended.")
        XCTAssertFalse(notifications.delivered.contains { $0.identifier == "tapped" },
                       "A notification restored while the login ended must not stay.")
    }

    func testActionOfAnEndedLoginDoesNotJoinTheMuteOfTheNextLogin() async throws {
        let notifications = deliveredOfTwoChannels()
        let server = Server()
        let sessionOfFirstAccount = NotificationActionSession()
        try switchAccount()
        let muteOfSecondAccount = try startMute(tapped: "same channel", server: server, notifications: notifications)
        await waitUntil("the mute of the second account is sent") { server.requests == 1 }

        let lateMute = try startMute(tapped: "tapped", server: server, notifications: notifications, session: sessionOfFirstAccount)
        var lateMuteEnded = false
        let watcher = Task {
            _ = await lateMute.value
            lateMuteEnded = true
        }
        // Without the check, the late action joins the running mute and only ends with it.
        await waitUntil("the late action ends or joins") { lateMuteEnded || self.actionsSharingTheMute() == 2 }
        let forbidden = APIClientError.httpURLResponseError(statusCode: .forbidden, artemisError: nil)
        server.answerRemaining(.failure(error: forbidden))
        _ = await muteOfSecondAccount.value
        let lateMuted = await lateMute.value
        await watcher.value

        XCTAssertFalse(lateMuted)
        XCTAssertEqual(server.requests, 1)
        XCTAssertEqual(notifications.added.map(\.identifier), ["same channel"],
                       "The notification of the ended login must not be restored under the next one.")
    }
}
