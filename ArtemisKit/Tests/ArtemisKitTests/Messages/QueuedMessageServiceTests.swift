import Common
import SharedModels
import XCTest
@testable import Messages

/// Queued messages and replies are sent by one sender, in the background as well: one upload per message at a time,
/// in the order of their conversation or thread, retried with a growing wait, and given up with one notification.
@MainActor
final class QueuedMessageServiceTests: XCTestCase {
    private var fixture: QueuedMessageSenderFixture!

    override func setUp() async throws {
        try await super.setUp()
        fixture = try QueuedMessageSenderFixture()
    }

    override func tearDown() async throws {
        fixture = nil
        try await super.tearDown()
    }

    // MARK: - Single flight and order

    func testADispatchedMessageIsUploadedOnceAlthoughDispatchedAgain() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("first")

        await service.dispatch()
        await service.dispatch()

        XCTAssertEqual(fixture.uploader.uploads.count, 1)
        let upload = try XCTUnwrap(fixture.uploader.uploads.first)
        XCTAssertEqual(upload.request.url?.absoluteString, "https://artemis.example/api/communication/courses/3/messages")
        XCTAssertEqual(upload.request.value(forHTTPHeaderField: "Cookie"), "jwt=token")
        XCTAssertFalse(upload.request.httpShouldHandleCookies)
        XCTAssertEqual(upload.tag.sessionID, fixture.session.sessionID)
    }

    func testMessagesOfAConversationAreSentOneAfterAnotherInOrder() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("first", secondsAgo: 2)
        try fixture.queueMessage("second", secondsAgo: 1)

        await service.dispatch()
        XCTAssertEqual(fixture.uploadedTexts(), ["first"])

        await fixture.uploader.finish(fixture.uploader.uploads[0])

        XCTAssertEqual(fixture.uploadedTexts(), ["first", "second"])
        XCTAssertEqual(try fixture.repository.fetchQueuedMessages(host: fixture.host).map(\.text), ["second"])
    }

    func testRepliesOfAThreadAndMessagesOfTheConversationAreSentSideBySide() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("message")
        try fixture.queueReply("reply", to: 11)

        await service.dispatch()

        XCTAssertEqual(Set(fixture.uploadedTexts()), ["message", "reply"])
        let reply = try XCTUnwrap(fixture.uploader.uploads.first { fixture.text(of: $0) == "reply" })
        XCTAssertEqual(reply.request.url?.absoluteString, "https://artemis.example/api/communication/courses/3/answer-messages")
    }

    func testAMessageThatFailedFinallyDoesNotHoldBackTheNext() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("first", secondsAgo: 2)
        try fixture.queueMessage("second", secondsAgo: 1)
        await service.dispatch()

        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: 403, body: "")

        XCTAssertEqual(fixture.uploadedTexts(), ["first", "second"])
    }

    // MARK: - Counting and giving up

    func testTheSeventhCountedFailureIsFinalAndNotifiesOnce() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        for attempt in 1...7 {
            let upload = try XCTUnwrap(fixture.uploader.uploads.last)
            await fixture.uploader.finish(upload, statusCode: 503, body: "")
            if attempt < 7 {
                XCTAssertEqual(fixture.uploader.uploads.count, attempt + 1, "Attempt \(attempt) is followed by another one")
                XCTAssertTrue(fixture.notifier.failures.isEmpty)
            }
        }

        let message = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first)
        XCTAssertTrue(message.hasFailedFinally)
        XCTAssertEqual(message.failedAttempts, 7)
        XCTAssertEqual(fixture.uploader.uploads.count, 7)
        XCTAssertEqual(fixture.notifier.failures, [QueuedMessageNotifierFake.Failure(
            text: "queued",
            route: QueuedMessageRoute(kind: .message, courseId: fixture.courseId, conversationId: fixture.conversationId),
            clientID: try XCTUnwrap(message.clientID),
            sessionID: try XCTUnwrap(fixture.session.sessionID))])
    }

    func testTheWaitGrowsByTenSecondsWithEveryFailedAttempt() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        for _ in 1...3 {
            await fixture.uploader.finish(try XCTUnwrap(fixture.uploader.uploads.last), statusCode: 500, body: "")
        }

        let waits = fixture.uploader.uploads.map { $0.earliestBeginDate?.timeIntervalSince(fixture.clock) }
        XCTAssertEqual(waits, [nil, 10, 20, 30])
    }

    func testAClientErrorIsFinalAtOnce() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: 404, body: "")

        XCTAssertEqual(fixture.uploader.uploads.count, 1)
        XCTAssertEqual(fixture.notifier.failures.count, 1)
        XCTAssertEqual(try fixture.repository.fetchQueuedMessages(host: fixture.host).first?.failedAttempts, 1)
    }

    func testTimeoutsAndRateLimitsAreRetried() async throws {
        for statusCode in [408, 429] {
            let result = QueuedMessageSendResult(fixture.outcome(statusCode: statusCode))
            XCTAssertEqual(result, .notSent(statusCode: statusCode, isFinal: false))
        }
    }

    func testAnUploadThatNeverLeftTheDeviceDoesNotCount() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: nil, body: "", error: URLError(.notConnectedToInternet), bytesSent: 0)

        let message = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first)
        XCTAssertEqual(message.failedAttempts, 0)
        XCTAssertEqual(fixture.uploader.uploads.count, 2, "The message waits for its next attempt")
        XCTAssertEqual(fixture.uploader.uploads[1].earliestBeginDate?.timeIntervalSince(fixture.clock), 10)
    }

    func testAMessageThatMayHaveReachedTheServerIsNotSentAgainWithoutTheUser() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: nil, body: "", error: URLError(.timedOut), bytesSent: 120)

        XCTAssertEqual(fixture.uploader.uploads.count, 1)
        XCTAssertTrue(try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first).hasFailedFinally)
        XCTAssertEqual(fixture.notifier.failures.count, 1)
    }

    func testRejectedCredentialsNeitherCountNorNotifyNorRetry() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: 401, body: "")
        await service.dispatch()

        let message = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first)
        XCTAssertEqual(message.failedAttempts, 0)
        XCTAssertFalse(message.hasFailedFinally)
        XCTAssertTrue(fixture.notifier.failures.isEmpty)
        XCTAssertEqual(fixture.uploader.uploads.count, 1)
    }

    func testTheUserSendsAFinallyFailedMessageAgainWithoutASecondNotification() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()
        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: 400, body: "")
        let clientID = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first?.clientID)

        await service.retry(clientID: clientID)
        await fixture.uploader.finish(fixture.uploader.uploads[1], statusCode: 400, body: "")

        XCTAssertEqual(fixture.uploader.uploads.count, 2)
        XCTAssertEqual(fixture.notifier.failures.count, 1)

        await service.retry(clientID: clientID)
        await fixture.uploader.finish(fixture.uploader.uploads[2])

        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty)
        XCTAssertEqual(fixture.notifier.removed, [clientID])
    }

    func testARetryWaitsForTheMessagesQueuedAfterIt() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("first", secondsAgo: 2)
        try fixture.queueMessage("second", secondsAgo: 1)
        await service.dispatch()
        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: 403, body: "")
        XCTAssertEqual(fixture.uploadedTexts(), ["first", "second"])
        let first = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first { $0.text == "first" }?.clientID)

        await service.retry(clientID: first)
        XCTAssertEqual(fixture.uploadedTexts(), ["first", "second"], "The conversation sends one message at a time")

        await fixture.uploader.finish(fixture.uploader.uploads[1])
        XCTAssertEqual(fixture.uploadedTexts(), ["first", "second", "first"])
    }

    // MARK: - Success and sessions

    func testASentMessageLeavesTheQueueAndTellsTheScreens() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()
        let changed = expectation(forNotification: .queuedMessagesDidChange, object: nil)

        await fixture.uploader.finish(fixture.uploader.uploads[0])

        await fulfillment(of: [changed], timeout: 1)
        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty)
        XCTAssertEqual(fixture.notifier.removed, [fixture.uploader.uploads[0].tag.clientID])
    }

    func testAReplyThatFailedFinallyOpensItsThread() async throws {
        let service = fixture.makeService()
        try fixture.queueReply("reply", to: 11)
        await service.dispatch()

        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: 403, body: "")

        let route = try XCTUnwrap(fixture.notifier.failures.first?.route)
        XCTAssertEqual(route.kind, .reply(postId: 11))
        XCTAssertEqual(route.target, "courses/3/communication?conversationId=7&focusPostId=11")
        XCTAssertEqual(QueuedMessageFailureNotifier.content(of: "reply", route: route, sessionID: try XCTUnwrap(fixture.session.sessionID))
                        .userInfo["target"] as? String, route.target)
    }

    func testAnUploadThatEndsAfterItsSessionEndedChangesNothing() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        fixture.session.sessionID = UUID()
        await fixture.uploader.finish(fixture.uploader.uploads[0], statusCode: 404, body: "")

        let message = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first)
        XCTAssertEqual(message.failedAttempts, 0)
        XCTAssertTrue(fixture.notifier.failures.isEmpty)
    }

    func testNothingIsUploadedWithoutASession() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        fixture.session.sessionID = nil

        await service.dispatch()

        XCTAssertTrue(fixture.uploader.uploads.isEmpty)
    }

    func testTheEndOfASessionCancelsItsUploads() async throws {
        let service = fixture.makeService()
        let sessionID = try XCTUnwrap(fixture.session.sessionID)

        service.sessionEnded(sessionID)

        XCTAssertEqual(fixture.uploader.cancelledSessions, [sessionID])
    }
}
