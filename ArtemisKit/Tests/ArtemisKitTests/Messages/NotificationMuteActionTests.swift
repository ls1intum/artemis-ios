import APIClient
import Common
import PushNotifications
import UserNotifications
import XCTest
@testable import Messages

/// Muting from a notification ignored the server's answer and always removed the channel's notifications, so a failed
/// mute looked like a successful one. Notifications go away only after the server muted the channel, a transient
/// failure is tried once more, and a failed mute brings the tapped notification back quietly.
final class NotificationMuteActionTests: XCTestCase {

    private final class Notifications: DeliveredNotifications {
        var delivered: [UNNotificationRequest]
        var removed: [String] = []
        var added: [UNNotificationRequest] = []

        init(delivered: [UNNotificationRequest]) {
            self.delivered = delivered
        }

        func deliveredRequests() async -> [UNNotificationRequest] {
            delivered
        }

        func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
            removed += identifiers
        }

        func add(_ request: UNNotificationRequest) async throws {
            added.append(request)
        }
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
                                                                         retryDelay: .zero) {
            requests += 1
            return remaining.removeFirst()
        }
        return (muted, requests)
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
}
