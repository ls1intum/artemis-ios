import APIClient
import PushNotifications
import UIKit
import UserNotifications
import UserStore
import XCTest
@testable import ArtemisKit
@testable import Messages

/// A tap, Reply, Mute or Save on a notification of an ended login session acted as the next account: the action was
/// sent with the next account's credentials, and a reply that could not be sent was kept as a draft of the next account.
@MainActor
final class NotificationSessionGateTests: XCTestCase {
    private let key = MessagesRepository.DraftKey(host: "artemis.example", courseId: 3, conversationId: 275, messageId: 51)
    private var session: LoginSessionStub!
    private var gate: GateSessionStub!
    private var removed: [String] = []

    override func setUp() async throws {
        try await super.setUp()
        session = LoginSessionStub()
        gate = GateSessionStub()
        removed = []
        RecordingURLProtocol.reset()
        URLProtocol.registerClass(RecordingURLProtocol.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(RecordingURLProtocol.self)
        RecordingURLProtocol.reset()
        session = nil
        gate = nil
        try await super.tearDown()
    }

    // MARK: - Notifications of an ended session

    func testNotificationOfTheCurrentSessionActs() {
        let delegate = makeDelegate()

        XCTAssertEqual(delegate.currentSession(of: request(sessionID: gate.sessionID?.uuidString)), gate.sessionID)
        XCTAssertEqual(removed, [])
    }

    func testNotificationWithoutASessionBelongsToTheCurrentOne() {
        let delegate = makeDelegate()

        XCTAssertEqual(delegate.currentSession(of: request(sessionID: nil)), gate.sessionID)
    }

    func testNotificationWithoutASessionIsOnlyRemovedWhileLoggedOut() {
        gate.sessionID = nil
        let delegate = makeDelegate()

        XCTAssertNil(delegate.currentSession(of: request(sessionID: nil)))
        XCTAssertEqual(removed, ["notification"])
    }

    func testNotificationOfAnEndedSessionIsOnlyRemoved() {
        let endedSessionID = gate.sessionID
        gate.sessionID = UUID()
        let delegate = makeDelegate()

        XCTAssertNil(delegate.currentSession(of: request(sessionID: endedSessionID?.uuidString)))
        XCTAssertEqual(removed, ["notification"])
    }

    func testNotificationWithAMalformedSessionIsOnlyRemoved() {
        let delegate = makeDelegate()

        XCTAssertNil(delegate.currentSession(of: request(sessionID: "not a session")))
        XCTAssertEqual(removed, ["notification"])
    }

    func testTapOrActionOnANotificationOfTheCurrentSessionRuns() async {
        var sessionIDs: [UUID] = []
        let completed = expectation(description: "completed")

        makeDelegate().handleResponse(to: request(sessionID: gate.sessionID?.uuidString),
                                      targetURL: nil,
                                      action: { sessionID in
                                          sessionIDs.append(sessionID)
                                          return nil
                                      },
                                      completionHandler: { completed.fulfill() })
        await fulfillment(of: [completed], timeout: 5)

        XCTAssertEqual(sessionIDs, [gate.sessionID].compactMap { $0 })
    }

    func testTapOrActionOnANotificationOfAnEndedSessionRunsNothing() {
        var actions = 0
        let completions = Locked(0)

        makeDelegate().handleResponse(to: request(sessionID: UUID().uuidString),
                                      targetURL: "courses/3/communication?conversationId=275",
                                      action: { _ in
                                          actions += 1
                                          return nil
                                      },
                                      completionHandler: { completions.value += 1 })

        XCTAssertEqual(actions, 0, "Neither an action nor the deep link may run")
        XCTAssertEqual(completions.value, 1)
        XCTAssertEqual(removed, ["notification"])
    }

    func testNotificationOfAnEndedSessionIsNotShown() {
        XCTAssertEqual(makeDelegate().foregroundPresentation(of: request(sessionID: UUID().uuidString)), [])
    }

    func testSessionExpiredReminderExpiresItsSession() {
        let sessionID = gate.sessionID
        let reminder = request(sessionID: sessionID?.uuidString, identifier: LocalNotificationIdentifiers.sessionExpired)

        _ = makeDelegate().foregroundPresentation(of: reminder)

        XCTAssertTrue(gate.tokenExpired)
        XCTAssertNil(gate.sessionID)
    }

    func testSessionExpiredReminderOfAnEndedSessionLeavesTheCurrentSessionAlone() {
        let reminder = request(sessionID: UUID().uuidString, identifier: LocalNotificationIdentifiers.sessionExpired)
        let currentSessionID = gate.sessionID

        XCTAssertEqual(makeDelegate().foregroundPresentation(of: reminder), [])

        XCTAssertFalse(gate.tokenExpired, "The reminder must not expire the next session")
        XCTAssertEqual(gate.sessionID, currentSessionID)
    }

    func testSessionExpiredReminderLeavesALoginThatBeganAfterTheCheckAlone() {
        let reminder = request(sessionID: gate.sessionID?.uuidString, identifier: LocalNotificationIdentifiers.sessionExpired)
        let nextSessionID = UUID()
        // The session of the reminder ends, and the next login begins, right after the reminder was checked.
        gate.sessionAfterFirstCheck = nextSessionID

        _ = makeDelegate().foregroundPresentation(of: reminder)

        XCTAssertFalse(gate.tokenExpired, "The reminder must not expire the next session")
        XCTAssertEqual(gate.sessionID, nextSessionID)
    }

    // MARK: - Actions

    func testActionOfAnEndedSessionSendsNothing() async throws {
        let completed = expectation(description: "completed")
        // The session of the notification ended before the action started. No current session is ever this one.
        let action = NotificationAction(session: NotificationActionSession(sessionID: UUID()), keep: nil, perform: {
            _ = await APIClient().sendRequest(SessionProbeRequest())
            return .done
        })

        NotificationActionOperation.run(action,
                                        repository: try MessagesRepository(inMemory: true),
                                        completionHandler: { completed.fulfill() },
                                        beginBackgroundTask: { _ in UIBackgroundTaskIdentifier(rawValue: 7) },
                                        endBackgroundTask: { _ in })
        await fulfillment(of: [completed], timeout: 5)

        XCTAssertEqual(RecordingURLProtocol.requests, [], "The action must not be sent with the credentials of the next account")
    }

    func testActionOfNoSessionSendsNothing() async throws {
        let completed = expectation(description: "completed")
        let action = NotificationAction(session: NotificationActionSession(sessionID: nil), keep: nil, perform: {
            _ = await APIClient().sendRequest(SessionProbeRequest())
            return .done
        })

        NotificationActionOperation.run(action,
                                        repository: try MessagesRepository(inMemory: true),
                                        completionHandler: { completed.fulfill() },
                                        beginBackgroundTask: { _ in UIBackgroundTaskIdentifier(rawValue: 7) },
                                        endBackgroundTask: { _ in })
        await fulfillment(of: [completed], timeout: 5)

        XCTAssertEqual(RecordingURLProtocol.requests, [])
    }

    func testMarkAsReadOfAnEndedSessionSendsNothing() async throws {
        let completed = expectation(description: "completed")
        let json = """
        {"author":"A","channel":"C","course":"K","userId":1,"courseId":3,"channelId":275,"messageId":40,\
        "messageContent":"text","isReply":false}
        """
        let info = try PushNotificationCommunicationInfo(with: Data(json.utf8))
        let request = UNNotificationRequest(identifier: "read", content: UNMutableNotificationContent(), trigger: nil)
        // The session of the notification ended before the action started. No current session is ever this one.
        let endedSessionID = UUID()
        let action = NotificationAction.markAsRead(info: info, request: request, sessionID: endedSessionID)
        XCTAssertEqual(action.session.sessionID, endedSessionID, "The action belongs to the session of its notification")

        NotificationActionOperation.run(action,
                                        repository: try MessagesRepository(inMemory: true),
                                        completionHandler: { completed.fulfill() },
                                        beginBackgroundTask: { _ in UIBackgroundTaskIdentifier(rawValue: 7) },
                                        endBackgroundTask: { _ in })
        await fulfillment(of: [completed], timeout: 5)

        XCTAssertEqual(RecordingURLProtocol.requests, [], "Mark as read must not be sent with the credentials of the next account")
    }

    func testFailedReplyOfAnEndedSessionIsNotKeptAsDraft() throws {
        let repository = try MessagesRepository(inMemory: true)
        let operation = NotificationActionOperation(repository: repository, session: NotificationActionSession(session)) {}
        operation.keepOnFailure { repository in
            try? repository.appendAnswerDraft("reply of the previous account", for: self.key)
        }

        session.sessionID = UUID()
        operation.finish(.failed)

        XCTAssertEqual(try repository.currentDraft(for: key), "")
    }

    func testFailedReplyOfNoSessionIsNotKeptAsDraft() throws {
        let repository = try MessagesRepository(inMemory: true)
        session.sessionID = nil
        let operation = NotificationActionOperation(repository: repository, session: NotificationActionSession(session)) {}
        operation.keepOnFailure { repository in
            try? repository.appendAnswerDraft("reply while logged out", for: self.key)
        }

        operation.finish(.failed)

        XCTAssertEqual(try repository.currentDraft(for: key), "")
    }

    func testLateSuccessAfterTheSessionEndedLeavesTheDraftsAlone() throws {
        let repository = try MessagesRepository(inMemory: true)
        let operation = NotificationActionOperation(repository: repository, session: NotificationActionSession(session)) {}
        operation.keepOnFailure { repository in
            try? repository.appendAnswerDraft("reply", for: self.key)
        }
        operation.finish(.unconfirmed)

        session.sessionID = UUID()
        operation.finish(.sent)

        XCTAssertEqual(try repository.currentDraft(for: key), "reply")
    }

    func testMuteSessionOfNoLoginIsNotCurrent() {
        session.sessionID = nil

        XCTAssertFalse(NotificationActionSession(session).isCurrent)
    }

    func testMuteSessionEndsWithItsLogin() {
        let muteSession = NotificationActionSession(sessionID: session.sessionID, session: session)
        XCTAssertTrue(muteSession.isCurrent)

        session.sessionID = UUID()

        XCTAssertFalse(muteSession.isCurrent)
    }

    private func makeDelegate() -> AppDelegate {
        let delegate = AppDelegate()
        delegate.notificationSession = gate
        delegate.removeDeliveredNotifications = { [weak self] in self?.removed += $0 }
        return delegate
    }

    private func request(sessionID: String?, identifier: String = "notification") -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        if let sessionID {
            content.userInfo = ["sessionID": sessionID]
        }
        return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }
}

/// A login session of the test's own that checks notifications like the core does: a notification belongs to the
/// current session if it names it or names none, and nothing belongs to a missing session.
private final class GateSessionStub: NotificationGateSession {
    var sessionID: UUID? = UUID()
    var tokenExpired = false
    /// The session that is current once the first check is over, to end a session right after it was checked.
    var sessionAfterFirstCheck: UUID??

    func performIfCurrent<T>(_ sessionID: UUID?, _ body: () throws -> T) rethrows -> T? {
        defer {
            if let next = sessionAfterFirstCheck {
                self.sessionID = next
                sessionAfterFirstCheck = nil
            }
        }
        guard let sessionID, sessionID == self.sessionID else {
            return nil
        }
        return try body()
    }

    func belongsToCurrentSession(userInfo: [AnyHashable: Any]) -> Bool {
        guard let currentSessionID = sessionID else {
            return false
        }
        guard let value = userInfo["sessionID"] else {
            return true
        }
        return (value as? String).flatMap(UUID.init(uuidString:)) == currentSessionID
    }

    func setTokenExpired(expired: Bool) {
        tokenExpired = expired
    }

    func endSession(ifCurrent sessionID: UUID) -> Bool {
        guard sessionID == self.sessionID else {
            return false
        }
        self.sessionID = nil
        return true
    }
}
