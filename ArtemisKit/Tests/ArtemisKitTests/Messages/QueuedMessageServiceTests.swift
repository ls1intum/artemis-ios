import Common
import SharedModels
import XCTest
@testable import Messages

/// Queued messages and replies are sent by one sender, in the background as well: one attempt per message at a time,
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

    func testADispatchedMessageIsSentOnceAlthoughDispatchedAgain() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("first")

        await service.dispatch()
        await service.dispatch()

        XCTAssertEqual(fixture.transport.sends.count, 1)
        let send = try XCTUnwrap(fixture.transport.sends.first)
        XCTAssertEqual(send.route.resourceName, "api/communication/courses/3/messages")
        XCTAssertEqual(send.sessionID, fixture.session.sessionID)
    }

    func testMessagesOfAConversationAreSentOneAfterAnotherInOrder() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("first", secondsAgo: 2)
        try fixture.queueMessage("second", secondsAgo: 1)

        await service.dispatch()
        XCTAssertEqual(fixture.sentTexts(), ["first"])

        try await fixture.finish(0, of: service)

        XCTAssertEqual(fixture.sentTexts(), ["first", "second"])
        XCTAssertEqual(try fixture.repository.fetchQueuedMessages(host: fixture.host).map(\.text), ["second"])
    }

    func testRepliesOfAThreadAndMessagesOfTheConversationAreSentSideBySide() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("message")
        try fixture.queueReply("reply", to: 11)

        await service.dispatch()

        XCTAssertEqual(Set(fixture.sentTexts()), ["message", "reply"])
        let reply = try XCTUnwrap(fixture.transport.sends.first { $0.text == "reply" })
        XCTAssertEqual(reply.route.resourceName, "api/communication/courses/3/answer-messages")
    }

    func testAMessageThatFailedFinallyDoesNotHoldBackTheNext() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("first", secondsAgo: 2)
        try fixture.queueMessage("second", secondsAgo: 1)
        await service.dispatch()

        try await fixture.finish(0, of: service, with: .notSent(isFinal: true))

        XCTAssertEqual(fixture.sentTexts(), ["first", "second"])
    }

    // MARK: - Counting and giving up

    func testTheSeventhCountedFailureIsFinalAndNotifiesOnce() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        for attempt in 1...7 {
            XCTAssertTrue(fixture.notifier.failures.isEmpty)
            XCTAssertEqual(fixture.transport.sends.count, attempt)
            try await fixture.finish(attempt - 1, of: service, with: .notSent(isFinal: false))
            fixture.clock.addTimeInterval(QueuedMessageSchedule.retryStep * Double(attempt))
            await service.dispatch()
        }

        let message = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first)
        XCTAssertTrue(message.hasFailedFinally)
        XCTAssertEqual(message.failedAttempts, 7)
        XCTAssertEqual(fixture.transport.sends.count, 7)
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

        for attempt in 1...3 {
            try await fixture.finish(attempt - 1, of: service, with: .notSent(isFinal: false))
            fixture.clock.addTimeInterval(QueuedMessageSchedule.retryStep * Double(attempt) - 1)
            await service.dispatch()
            XCTAssertEqual(fixture.transport.sends.count, attempt, "The wait is not over yet")
            fixture.clock.addTimeInterval(1)
            await service.dispatch()
            XCTAssertEqual(fixture.transport.sends.count, attempt + 1)
        }
    }

    func testTheNextAttemptStartsAfterTheWaitWithoutAnotherTrigger() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()
        try await fixture.finish(0, of: service, with: .notSent(isFinal: false))
        try await fixture.poll("the sender waits") { fixture.waitDurations.value == [.seconds(10)] }

        fixture.clock.addTimeInterval(QueuedMessageSchedule.retryStep)
        await fixture.waits.end()

        try await fixture.poll("the message was sent again") { fixture.transport.sends.count == 2 }
    }

    func testAClientErrorIsFinalAtOnce() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        try await fixture.finish(0, of: service, with: .notSent(isFinal: true))

        XCTAssertEqual(fixture.transport.sends.count, 1)
        XCTAssertEqual(fixture.notifier.failures.count, 1)
        XCTAssertEqual(try fixture.repository.fetchQueuedMessages(host: fixture.host).first?.failedAttempts, 1)
    }

    func testAnAttemptThatNeverLeftTheDeviceDoesNotCount() async throws {
        let service = fixture.makeService()
        let message = try fixture.queueMessage("queued")
        await service.dispatch()

        try await fixture.finish(0, of: service, with: .notTransmitted)

        XCTAssertEqual(message.failedAttempts, 0)
        XCTAssertNil(message.sendAttemptID, "A later launch must not take it for sent")
        XCTAssertEqual(fixture.transport.sends.count, 1, "The message waits for its next attempt")
        fixture.clock.addTimeInterval(QueuedMessageSchedule.retryStep)
        await service.dispatch()
        XCTAssertEqual(fixture.transport.sends.count, 2)
    }

    func testAMessageThatMayHaveReachedTheServerIsNotSentAgainWithoutTheUser() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        try await fixture.finish(0, of: service, with: .uncertain)

        XCTAssertEqual(fixture.transport.sends.count, 1)
        XCTAssertTrue(try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first).hasFailedFinally)
        XCTAssertEqual(fixture.notifier.failures.count, 1)
    }

    func testRejectedCredentialsNeitherCountNorNotifyNorRetry() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        try await fixture.finish(0, of: service, with: .unauthorized)
        await service.dispatch()

        let message = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first)
        XCTAssertEqual(message.failedAttempts, 0)
        XCTAssertFalse(message.hasFailedFinally)
        XCTAssertTrue(fixture.notifier.failures.isEmpty)
        XCTAssertEqual(fixture.transport.sends.count, 1)
    }

    func testTheUserSendsAFinallyFailedMessageAgainWithoutASecondNotification() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()
        try await fixture.finish(0, of: service, with: .notSent(isFinal: true))
        let clientID = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first?.clientID)

        await service.retry(clientID: clientID)
        try await fixture.finish(1, of: service, with: .notSent(isFinal: true))

        XCTAssertEqual(fixture.transport.sends.count, 2)
        XCTAssertEqual(fixture.notifier.failures.count, 1)

        await service.retry(clientID: clientID)
        try await fixture.finish(2, of: service)

        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty)
        XCTAssertEqual(fixture.notifier.removed, [clientID])
    }

    func testARetryWaitsForTheMessagesQueuedAfterIt() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("first", secondsAgo: 2)
        try fixture.queueMessage("second", secondsAgo: 1)
        await service.dispatch()
        try await fixture.finish(0, of: service, with: .notSent(isFinal: true))
        XCTAssertEqual(fixture.sentTexts(), ["first", "second"])
        let first = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first { $0.text == "first" }?.clientID)

        await service.retry(clientID: first)
        XCTAssertEqual(fixture.sentTexts(), ["first", "second"], "The conversation sends one message at a time")

        try await fixture.finish(1, of: service)
        XCTAssertEqual(fixture.sentTexts(), ["first", "second", "first"])
    }

    // MARK: - Success and sessions

    func testASentMessageLeavesTheQueueAndTellsTheScreens() async throws {
        let service = fixture.makeService()
        let clientID = try XCTUnwrap(try fixture.queueMessage("queued").clientID)
        await service.dispatch()
        let changed = expectation(forNotification: .queuedMessagesDidChange, object: nil)

        try await fixture.finish(0, of: service)

        await fulfillment(of: [changed], timeout: 1)
        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty)
        XCTAssertEqual(fixture.notifier.removed, [clientID])
    }

    func testAReplyThatFailedFinallyOpensItsThread() async throws {
        let service = fixture.makeService()
        try fixture.queueReply("reply", to: 11)
        await service.dispatch()

        try await fixture.finish(0, of: service, with: .notSent(isFinal: true))

        let route = try XCTUnwrap(fixture.notifier.failures.first?.route)
        XCTAssertEqual(route.kind, .reply(postId: 11))
        XCTAssertEqual(route.target, "courses/3/communication?conversationId=7&focusPostId=11")
        XCTAssertEqual(QueuedMessageFailureNotifier.content(of: "reply", route: route, sessionID: try XCTUnwrap(fixture.session.sessionID))
                        .userInfo["target"] as? String, route.target)
    }

    func testAnAttemptThatEndsAfterItsSessionEndedChangesNothing() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        fixture.session.sessionID = UUID()
        try await fixture.finish(0, of: service, with: .notSent(isFinal: true))

        let message = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first)
        XCTAssertEqual(message.failedAttempts, 0)
        XCTAssertTrue(fixture.notifier.failures.isEmpty)
    }

    func testNothingIsSentWithoutASession() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        fixture.session.sessionID = nil

        await service.dispatch()

        XCTAssertTrue(fixture.transport.sends.isEmpty)
    }

    func testTheEndOfASessionCancelsItsAttempts() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()
        XCTAssertTrue(service.hasPendingMessages())

        service.sessionEnded(try XCTUnwrap(fixture.session.sessionID))

        try await fixture.poll("the attempt was cancelled") { fixture.transport.cancellations == 1 }
        XCTAssertTrue(service.runningAttempts.isEmpty)
    }
}
