import APIClient
import Common
import Foundation
import SharedModels
import UserStore
import XCTest
@testable import Messages

/// A message of someone else that arrives while the user reads a conversation is read, also when the conversation was
/// opened outside the Messages tab, where no list tells the server so.
@MainActor
final class ConversationLiveReadTests: XCTestCase {
    private let ownId: Int64 = 1
    private let otherId: Int64 = 2

    private final class Reading {
        var isReading = true
    }

    private var conversationId: Int64 {
        MessagesServiceStub.conversation.id
    }

    private func makeModel(calls: ConversationReadCalls,
                           reading: Reading,
                           isMuted: Bool = false,
                           readsVisibleMessages: Bool = true,
                           loginSession: MessagesLoginSession? = nil) throws -> ConversationViewModel {
        var channel = Channel(id: conversationId)
        channel.isMuted = isMuted
        return try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: XCTUnwrap(Conversation(conversation: channel)),
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: ConversationReadService(calls: calls),
            loginSession: loginSession,
            skipLoadingData: true,
            isReading: { _ in reading.isReading },
            currentUserId: { [ownId] in ownId },
            readsVisibleMessages: readsVisibleMessages,
            subscribeToSocket: false)
    }

    private func calls() -> ConversationReadCalls {
        ConversationReadCalls(before: [], after: [])
    }

    private func event(_ action: MetisCrudAction = .create, by author: Int64?, in conversationId: Int64? = nil) -> MessageWebsocketDTO {
        var message = Message(id: 70)
        message.author = author.map { ConversationUser(id: $0) }
        message.conversation = .channel(conversation: Channel(id: conversationId ?? self.conversationId))
        return MessageWebsocketDTO(post: message, action: action, notification: nil)
    }

    /// Delivers the events on the live websocket path and waits until a read they started has been sent.
    private func deliver(_ events: MessageWebsocketDTO..., to model: ConversationViewModel) async {
        let (stream, continuation) = AsyncStream.makeStream(of: MessageWebsocketDTO.self)
        model.listen(to: stream)
        events.forEach { continuation.yield($0) }
        continuation.finish()
        await model.socketTask?.value
        await model.readTask?.value
    }

    func testMessageOfSomeoneElseWhileReadingIsRead() async throws {
        let calls = calls()
        let model = try makeModel(calls: calls, reading: Reading())

        await deliver(event(by: otherId), to: model)

        XCTAssertEqual(calls.readConversations, [conversationId])
    }

    func testMessageWithoutAuthorWhileReadingIsRead() async throws {
        let calls = calls()
        let model = try makeModel(calls: calls, reading: Reading())

        await deliver(event(by: nil), to: model)

        XCTAssertEqual(calls.readConversations, [conversationId])
    }

    func testMessageWhileNotReadingIsNotRead() async throws {
        let calls = calls()
        let reading = Reading()
        reading.isReading = false
        let model = try makeModel(calls: calls, reading: reading)

        await deliver(event(by: otherId), to: model)

        XCTAssertEqual(calls.readConversations, [])
    }

    func testOwnMessageIsNotRead() async throws {
        let calls = calls()
        let model = try makeModel(calls: calls, reading: Reading())

        await deliver(event(by: ownId), to: model)

        XCTAssertEqual(calls.readConversations, [])
    }

    func testMessageOfAnotherConversationIsNotRead() async throws {
        let calls = calls()
        let model = try makeModel(calls: calls, reading: Reading())

        await deliver(event(by: otherId, in: conversationId + 1), to: model)

        XCTAssertEqual(calls.readConversations, [])
    }

    func testMutedConversationIsNotRead() async throws {
        let calls = calls()
        let model = try makeModel(calls: calls, reading: Reading(), isMuted: true)

        await deliver(event(by: otherId), to: model)

        XCTAssertEqual(calls.readConversations, [])
    }

    func testEditsAndDeletionsAreNotRead() async throws {
        let calls = calls()
        let model = try makeModel(calls: calls, reading: Reading())

        await deliver(event(.update, by: otherId), event(.delete, by: otherId), to: model)

        XCTAssertEqual(calls.readConversations, [])
    }

    func testHelperModelOfAThreadDoesNotRead() async throws {
        let calls = calls()
        let model = try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: ConversationReadService(calls: calls),
            skipLoadingData: true,
            isReading: { _ in true },
            currentUserId: { [ownId] in ownId },
            subscribeToSocket: false)

        await deliver(event(by: otherId), to: model)

        XCTAssertFalse(model.readsVisibleMessages)
        XCTAssertEqual(calls.readConversations, [])
    }

    func testMessageArrivingUnseenReplacesAReadNotSentYet() async throws {
        let calls = calls()
        let reading = Reading()
        let model = try makeModel(calls: calls, reading: reading)

        // Both arrive before the read task runs: the second one was not seen, so nothing may be marked as read.
        model.readIfReading(event(by: otherId))
        let pending = try XCTUnwrap(model.readTask)
        reading.isReading = false
        model.readIfReading(event(by: otherId))
        await pending.value

        XCTAssertNil(model.readTask)
        XCTAssertEqual(calls.readConversations, [])
    }

    func testOwnMessageLeavesAReadNotSentYet() async throws {
        let calls = calls()
        let model = try makeModel(calls: calls, reading: Reading())

        model.readIfReading(event(by: otherId))
        let pending = try XCTUnwrap(model.readTask)
        model.readIfReading(event(by: ownId))
        await pending.value

        XCTAssertEqual(calls.readConversations, [conversationId])
    }

    func testReplayedMessageIsNotReadAgain() async throws {
        let calls = calls()
        calls.messages = .done(response: [])
        let gate = NotificationMuteActionTests.Gate()
        calls.messagesGate = gate
        let model = try makeModel(calls: calls, reading: Reading())

        let reconcile = Task { await model.reconcileLoadedMessages() }
        try await waitUntilHolding(gate)
        // Seen live while the reconcile loads; the reconcile replays it afterwards.
        await deliver(event(by: otherId), to: model)
        gate.open()
        _ = await reconcile.value
        await model.readTask?.value

        // One read of the live message and one of the reloaded messages, but none of the replayed message.
        XCTAssertEqual(calls.readConversations, [conversationId, conversationId])
    }

    func testOwnSentMessageIsNotRead() async throws {
        let calls = calls()
        let model = try makeModel(calls: calls, reading: Reading())
        var sent = Message(id: 71)
        sent.author = ConversationUser(id: otherId)
        sent.conversation = .channel(conversation: Channel(id: conversationId))

        // The model starts listening in a task, so post until it has. Inserting the same message again changes nothing.
        let sender = Task { [sent] in
            while !Task.isCancelled {
                NotificationCenter.default.post(name: .newMessageSent, object: nil, userInfo: ["message": sent])
                await Task.yield()
            }
        }
        await waitUntil("the sent message is shown") { [model] in model.messages.contains(.of(id: 71)) }
        sender.cancel()

        XCTAssertNil(model.readTask)
        XCTAssertEqual(calls.readConversations, [])
    }

    private func waitUntilHolding(_ gate: NotificationMuteActionTests.Gate) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !gate.isHolding && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(gate.isHolding, "The messages are being loaded")
    }
}
