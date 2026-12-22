import Common
import SharedModels
import XCTest
@testable import Messages

/// Uploads of an earlier launch keep their messages from being sent twice, an attempt that may have reached the server
/// is never repeated without the user, and messages queued before the request was stored get it from the server.
@MainActor
final class QueuedMessageRecoveryTests: XCTestCase {
    private var fixture: QueuedMessageSenderFixture!

    override func setUp() async throws {
        try await super.setUp()
        fixture = try QueuedMessageSenderFixture()
    }

    override func tearDown() async throws {
        fixture = nil
        try await super.tearDown()
    }

    // MARK: - Uploads of an earlier launch

    func testUploadsOfAnEarlierLaunchKeepTheirMessagesFromBeingSentTwice() async throws {
        let message = try fixture.queueMessage("queued")
        let attemptID = UUID()
        message.uploadAttemptID = attemptID
        let tag = QueuedMessageUploadTag(clientID: try XCTUnwrap(message.clientID), attemptID: attemptID, sessionID: try XCTUnwrap(fixture.session.sessionID))
        fixture.uploader.pending = [tag]
        let service = fixture.makeService()

        await service.dispatch()
        XCTAssertTrue(fixture.uploader.uploads.isEmpty)

        await fixture.uploader.finish(tag: tag)
        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty)
    }

    func testUploadsOfAnotherSessionAreCancelledAtLaunch() async throws {
        let otherSession = UUID()
        fixture.uploader.pending = [QueuedMessageUploadTag(clientID: UUID(), attemptID: UUID(), sessionID: otherSession)]
        let service = fixture.makeService()

        await service.dispatch()

        XCTAssertEqual(fixture.uploader.cancelledSessions, [otherSession])
    }

    func testADispatchDuringTheTakeOverWaitsForIt() async throws {
        let message = try fixture.queueMessage("queued")
        let attemptID = UUID()
        message.uploadAttemptID = attemptID
        fixture.uploader.pending = [QueuedMessageUploadTag(clientID: try XCTUnwrap(message.clientID),
                                                           attemptID: attemptID,
                                                           sessionID: try XCTUnwrap(fixture.session.sessionID))]
        fixture.uploader.holdsPendingUploads = true
        let service = fixture.makeService()

        let first = Task { await service.dispatch() }
        let second = Task { await service.dispatch() }
        await Task.yield()
        fixture.uploader.releasePendingUploads()
        await first.value
        await second.value

        XCTAssertTrue(fixture.uploader.uploads.isEmpty)
    }

    func testTheTakeOverWaitsUntilTheQueueCanBeRead() async throws {
        let message = try fixture.queueMessage("queued")
        message.uploadAttemptID = UUID()
        try fixture.repository.saveQueueChange()
        let service = fixture.makeService()

        fixture.isServerAvailable = false
        await service.dispatch()
        fixture.isServerAvailable = true
        await service.dispatch()

        XCTAssertTrue(fixture.uploader.uploads.isEmpty, "An attempt of an earlier launch is found once the queue can be read")
    }

    func testCancelledWorkStartsNoLoadAfterTheTakeOver() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        fixture.uploader.holdsPendingUploads = true
        let service = fixture.makeService()

        let work = Task { await service.dispatch() }
        await Task.yield()
        work.cancel()
        fixture.uploader.releasePendingUploads()
        await work.value

        XCTAssertEqual(fixture.loads, 0)
        await service.dispatch()
        XCTAssertEqual(fixture.loads, 1, "The message is loaded by the next work")
    }

    func testAnAttemptThatNeverReportsItsEndIsGivenUpAfterTheGracePeriod() async throws {
        let message = try fixture.queueMessage("queued")
        message.uploadAttemptID = UUID()
        let service = fixture.makeService()

        await service.dispatch()
        XCTAssertTrue(fixture.uploader.uploads.isEmpty)

        await fixture.grace.end()

        try await fixture.poll("the message was given up") { fixture.notifier.failures.count == 1 }
        XCTAssertTrue(try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first).hasFailedFinally)
        XCTAssertTrue(fixture.uploader.uploads.isEmpty, "A message that may have been sent is not sent again without the user")
    }

    func testAReportedEndIsNotGivenUpWhileItIsHandled() async throws {
        let message = try fixture.queueMessage("queued")
        let attemptID = UUID()
        message.uploadAttemptID = attemptID
        let service = fixture.makeService()
        await service.dispatch()

        // The system reported the end, but the main actor has not handled it yet when the events were delivered.
        fixture.uploader.receivedAttempts.insert(attemptID)
        fixture.uploader.onEventsDelivered?()
        await fixture.grace.end()
        let tag = QueuedMessageUploadTag(clientID: try XCTUnwrap(message.clientID), attemptID: attemptID, sessionID: try XCTUnwrap(fixture.session.sessionID))
        await fixture.uploader.finish(tag: tag)

        XCTAssertTrue(fixture.notifier.failures.isEmpty)
        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty)
        XCTAssertTrue(fixture.uploader.uploads.isEmpty)
    }

    func testALateSuccessOfAGivenUpAttemptStillRemovesTheMessage() async throws {
        let message = try fixture.queueMessage("queued")
        let attemptID = UUID()
        message.uploadAttemptID = attemptID
        let service = fixture.makeService()
        await service.dispatch()
        fixture.uploader.onEventsDelivered?()
        try await fixture.poll("the message was given up") { fixture.notifier.failures.count == 1 }

        let tag = QueuedMessageUploadTag(clientID: try XCTUnwrap(message.clientID), attemptID: attemptID, sessionID: try XCTUnwrap(fixture.session.sessionID))
        await fixture.uploader.finish(tag: tag)

        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty)
        XCTAssertEqual(fixture.notifier.removed.count, 1)
    }

    // MARK: - Messages queued before their request was stored

    func testAMessageOfTheOldSchemaGetsItsRequestFromTheConversation() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        var channel = Channel.mock
        channel.id = Int64(fixture.conversationId)
        fixture.conversations = .done(response: [.channel(conversation: channel)])
        let service = fixture.makeService()

        await service.dispatch()

        try await fixture.poll("the message was uploaded") { fixture.uploader.uploads.count == 1 }
        XCTAssertNotNil(try fixture.repository.fetchQueuedMessages(host: fixture.host).first?.requestData)
    }

    func testAMessageOfTheOldSchemaForAConversationThatIsGoneFailsFinally() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        let service = fixture.makeService()

        await service.dispatch()

        try await fixture.poll("the message was given up") { fixture.notifier.failures.count == 1 }
        XCTAssertTrue(fixture.uploader.uploads.isEmpty)
    }

    func testAMessageOfTheOldSchemaWaitsWhenItsConversationCannotBeLoaded() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        fixture.conversations = .failure(error: UserFacingError(title: "offline"))
        let service = fixture.makeService()

        await service.dispatch()
        try await Task.sleep(for: .milliseconds(100))
        await service.dispatch()
        try await Task.sleep(for: .milliseconds(100))

        let message = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first)
        XCTAssertEqual(message.failedAttempts, 0)
        XCTAssertFalse(message.hasFailedFinally)
        XCTAssertTrue(fixture.uploader.uploads.isEmpty)
        XCTAssertEqual(fixture.loads, 1, "The load waits ten seconds before it is tried again")
    }

    func testAFailedLoadIsRepeatedAfterTheWaitWithoutAnotherTrigger() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        fixture.conversations = .failure(error: UserFacingError(title: "offline"))
        let service = fixture.makeService()
        await service.dispatch()
        XCTAssertEqual(fixture.loads, 1)

        var channel = Channel.mock
        channel.id = Int64(fixture.conversationId)
        fixture.conversations = .done(response: [.channel(conversation: channel)])
        fixture.clock.addTimeInterval(QueuedMessageSchedule.retryStep)
        await fixture.grace.end()

        try await fixture.poll("the message was uploaded") { fixture.uploader.uploads.count == 1 }
        XCTAssertEqual(fixture.loads, 2)
    }

    func testALoadThatIsCancelledReleasesTheMessageForLater() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        fixture.loadConversations = {
            // Like a request of `APIClient`, the load ends with a failure when its task is cancelled.
            while !Task.isCancelled {
                await Task.yield()
            }
            return .failure(error: UserFacingError(title: "cancelled"))
        }
        let service = fixture.makeService()

        let work = Task { await service.dispatch() }
        try await fixture.poll("the load started") { fixture.loads == 1 }
        work.cancel()
        await work.value
        fixture.loadConversations = nil
        var channel = Channel.mock
        channel.id = Int64(fixture.conversationId)
        fixture.conversations = .done(response: [.channel(conversation: channel)])
        await service.dispatch()

        XCTAssertEqual(fixture.loads, 1, "The message waits ten seconds before its conversation is loaded again")
        XCTAssertTrue(fixture.uploader.uploads.isEmpty)
        XCTAssertFalse(try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first).hasFailedFinally)
    }

    func testWorkInTheBackgroundWaitsForALoadThatAnotherCallStarted() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        var channel = Channel.mock
        channel.id = Int64(fixture.conversationId)
        let response: DataState<[Conversation]> = .done(response: [.channel(conversation: channel)])
        let load = TestGate()
        fixture.loadConversations = {
            await load.wait()
            return response
        }
        let service = fixture.makeService()
        let foreground = Task { await service.dispatch() }
        try await fixture.poll("the load started") { fixture.loads == 1 }

        var hasBackgroundWorkEnded = false
        let background = Task {
            await service.dispatch()
            hasBackgroundWorkEnded = true
        }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(hasBackgroundWorkEnded, "The background work ends only once the message has its upload")

        await load.end()
        await background.value
        await foreground.value
        XCTAssertEqual(fixture.uploader.uploads.count, 1)
    }

    func testTheUserCanSendAMessageOfTheOldSchemaAgainOnceItsConversationIsBack() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        let service = fixture.makeService()
        await service.dispatch()
        let clientID = try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first?.clientID)
        XCTAssertEqual(fixture.notifier.failures.count, 1)

        var channel = Channel.mock
        channel.id = Int64(fixture.conversationId)
        fixture.conversations = .done(response: [.channel(conversation: channel)])
        await service.retry(clientID: clientID)

        XCTAssertEqual(fixture.uploader.uploads.count, 1)
    }

    // MARK: - Failing saves

    func testASuccessThatCannotBeSavedIsNeverSentAgain() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        fixture.failsSaving = true
        await fixture.uploader.finish(fixture.uploader.uploads[0])
        await service.dispatch()
        XCTAssertEqual(fixture.uploader.uploads.count, 1)

        fixture.failsSaving = false
        let sent = expectation(forNotification: .newMessageSent, object: nil)
        await service.dispatch()
        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty, "The success is saved later")
        XCTAssertEqual(fixture.uploader.uploads.count, 1)
        await fulfillment(of: [sent], timeout: 1)
    }

    func testAGivenUpAttemptThatCannotBeSavedIsNeverSentAgain() async throws {
        let message = try fixture.queueMessage("queued")
        message.uploadAttemptID = UUID()
        try fixture.repository.saveQueueChange()
        let service = fixture.makeService()
        await service.dispatch()

        fixture.failsSaving = true
        fixture.uploader.onEventsDelivered?()
        try await Task.sleep(for: .milliseconds(50))
        await service.dispatch()
        XCTAssertTrue(fixture.uploader.uploads.isEmpty)
        XCTAssertTrue(fixture.notifier.failures.isEmpty)

        fixture.failsSaving = false
        await service.dispatch()
        XCTAssertTrue(try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first).hasFailedFinally)
        XCTAssertEqual(fixture.notifier.failures.count, 1)
        XCTAssertTrue(fixture.uploader.uploads.isEmpty)
    }

    // MARK: - Mapping

    func testOnlyTheCreatedPostWithoutARedirectCountsAsSent() {
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: 201)), .sent)
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: 200, wasRedirected: true)), .uncertain)
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: 200, body: "<html></html>")), .uncertain)
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: 401)), .unauthorized)
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: 500)), .notSent(statusCode: 500, isFinal: false))
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: 403)), .notSent(statusCode: 403, isFinal: true))
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: nil, error: URLError(.cannotFindHost), bytesSent: 0)),
                       .notSent(statusCode: nil, isFinal: false))
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: nil, error: URLError(.cancelled), bytesSent: 0)), .notTransmitted)
        XCTAssertEqual(QueuedMessageSendResult(fixture.outcome(statusCode: nil, error: URLError(.cancelled), bytesSent: 10)), .uncertain)
    }
}
