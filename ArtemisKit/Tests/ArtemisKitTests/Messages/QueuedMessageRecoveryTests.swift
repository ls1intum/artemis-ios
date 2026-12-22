import Common
import SharedModels
import XCTest
@testable import Messages

/// An attempt that may have reached the server, also one of an earlier launch, is never repeated without the user, and messages queued before the request was stored get it from the server.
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

    // MARK: - Attempts of an earlier launch

    func testAnAttemptThatWasRunningWhenTheAppEndedIsNotRepeatedWithoutTheUser() async throws {
        let message = try fixture.queueMessage("queued")
        message.sendAttemptID = UUID()
        let service = fixture.makeService()

        await service.dispatch()
        await service.dispatch()

        XCTAssertTrue(message.hasFailedFinally)
        XCTAssertEqual(fixture.notifier.failures.count, 1)
        XCTAssertTrue(fixture.transport.sends.isEmpty)

        await service.retry(clientID: try XCTUnwrap(message.clientID))
        XCTAssertEqual(fixture.transport.sends.count, 1)
    }

    func testAnAttemptOfAnEarlierLaunchIsFoundOnceTheQueueCanBeRead() async throws {
        let message = try fixture.queueMessage("queued")
        message.sendAttemptID = UUID()
        try fixture.repository.saveQueueChange()
        let service = fixture.makeService()

        fixture.isServerAvailable = false
        await service.dispatch()
        fixture.isServerAvailable = true
        await service.dispatch()

        XCTAssertTrue(message.hasFailedFinally)
        XCTAssertTrue(fixture.transport.sends.isEmpty)
    }

    func testCancelledWorkSendsAndLoadsNothing() async throws {
        try fixture.queueMessage("queued")
        try fixture.queueReply("reply", to: 11)
        let service = fixture.makeService()

        let work = Task { await service.dispatch() }
        work.cancel()
        await work.value

        XCTAssertTrue(fixture.transport.sends.isEmpty)
        await service.dispatch()
        XCTAssertEqual(fixture.transport.sends.count, 2, "The next work sends them")
    }

    // MARK: - Messages queued before their request was stored

    func testAMessageOfTheOldSchemaGetsItsRequestFromTheConversation() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        var channel = Channel.mock
        channel.id = Int64(fixture.conversationId)
        fixture.conversations = .done(response: [.channel(conversation: channel)])
        let service = fixture.makeService()

        await service.dispatch()

        try await fixture.poll("the message was sent") { fixture.transport.sends.count == 1 }
        XCTAssertNotNil(try fixture.repository.fetchQueuedMessages(host: fixture.host).first?.requestData)
    }

    func testAMessageOfTheOldSchemaForAConversationThatIsGoneFailsFinally() async throws {
        try fixture.queueMessage("old", hasRequest: false)
        let service = fixture.makeService()

        await service.dispatch()

        try await fixture.poll("the message was given up") { fixture.notifier.failures.count == 1 }
        XCTAssertTrue(fixture.transport.sends.isEmpty)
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
        XCTAssertTrue(fixture.transport.sends.isEmpty)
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
        await fixture.waits.end()

        try await fixture.poll("the message was sent") { fixture.transport.sends.count == 1 }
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
        XCTAssertTrue(fixture.transport.sends.isEmpty)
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
        XCTAssertFalse(hasBackgroundWorkEnded, "The background work ends only once the message is being sent")

        await load.end()
        await background.value
        await foreground.value
        XCTAssertEqual(fixture.transport.sends.count, 1)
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

        XCTAssertEqual(fixture.transport.sends.count, 1)
    }

    // MARK: - Failing saves

    func testASuccessThatCannotBeSavedIsNeverSentAgain() async throws {
        let service = fixture.makeService()
        try fixture.queueMessage("queued")
        await service.dispatch()

        fixture.failsSaving = true
        try await fixture.finish(0, of: service, message: Message(id: 5))
        await service.dispatch()
        XCTAssertEqual(fixture.transport.sends.count, 1)

        fixture.failsSaving = false
        let sent = expectation(forNotification: .newMessageSent, object: nil)
        await service.dispatch()
        XCTAssertTrue(try fixture.repository.fetchQueuedMessages(host: fixture.host).isEmpty, "The success is saved later")
        XCTAssertEqual(fixture.transport.sends.count, 1)
        await fulfillment(of: [sent], timeout: 1)
    }

    func testAGivenUpAttemptThatCannotBeSavedIsNeverSentAgain() async throws {
        let message = try fixture.queueMessage("queued")
        message.sendAttemptID = UUID()
        try fixture.repository.saveQueueChange()
        let service = fixture.makeService()

        fixture.failsSaving = true
        await service.dispatch()
        await service.dispatch()
        XCTAssertTrue(fixture.transport.sends.isEmpty)
        XCTAssertTrue(fixture.notifier.failures.isEmpty)

        fixture.failsSaving = false
        await service.dispatch()
        XCTAssertTrue(try XCTUnwrap(fixture.repository.fetchQueuedMessages(host: fixture.host).first).hasFailedFinally)
        XCTAssertEqual(fixture.notifier.failures.count, 1)
        XCTAssertTrue(fixture.transport.sends.isEmpty)
    }
}
