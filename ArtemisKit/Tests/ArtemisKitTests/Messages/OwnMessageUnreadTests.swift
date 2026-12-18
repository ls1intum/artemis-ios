import APIClient
import Common
import Foundation
import SharedModels
import XCTest
@testable import Messages

/// The server sends a new message also to its author, but never counts it as unread for them. The list counted it, so
/// every message the user sent showed as unread until the next reload.
@MainActor
final class OwnMessageUnreadTests: XCTestCase {

    /// Which conversation the user is reading.
    private final class Reading {
        var conversationIds: Set<Int64> = []
    }

    private let ownId: Int64 = 1
    private let otherId: Int64 = 2
    private let newMessageDate = Date(timeIntervalSince1970: 1_704_710_000)

    private func channel(unread: Int = 0) -> Channel {
        var channel = Channel(id: 7)
        channel.unreadMessagesCount = unread
        channel.isMuted = false
        return channel
    }

    /// The logged-in user is account 1 unless the test says otherwise.
    private func makeModel(with channel: Channel,
                           userId: Int64? = 1) -> (MessagesAvailableViewModel, ConversationReadCalls, Reading) {
        let conversations: [Conversation] = [.channel(conversation: channel)]
        let calls = ConversationReadCalls(before: conversations, after: conversations)
        let reading = Reading()
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course,
                                               messagesService: ConversationReadService(calls: calls),
                                               isReading: { reading.conversationIds.contains($0) },
                                               currentUserId: { userId })
        model.allConversations = .done(response: conversations)
        return (model, calls, reading)
    }

    /// What the server sends when someone posts in `channel`.
    private func created(in channel: Channel, by author: Int64?) -> MessageWebsocketDTO {
        var channel = channel
        channel.lastMessageDate = newMessageDate
        var message = Message(id: 99)
        message.author = author.map { ConversationUser(id: $0) }
        message.conversation = .channel(conversation: channel)
        return MessageWebsocketDTO(post: message, action: .create, notification: nil)
    }

    private func conversation(_ model: MessagesAvailableViewModel) -> BaseConversation? {
        model.allConversations.value?.first?.baseConversation
    }

    /// Waits until the read is held at the server, so that what follows happens while it is underway.
    private func waitUntilHolding(_ gate: NotificationMuteActionTests.Gate) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !gate.isHolding && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(gate.isHolding, "The read reached the server")
    }

    func testOwnMessageIsNotCountedButMovesTheConversationUp() {
        let open = channel(unread: 2)
        let (model, calls, _) = makeModel(with: open)

        model.onNewSocketMessageReceived(messageWebsocketDTO: created(in: open, by: ownId))

        XCTAssertEqual(conversation(model)?.unreadMessagesCount, 2)
        XCTAssertEqual(conversation(model)?.lastMessageDate, newMessageDate)
        XCTAssertEqual(calls.readConversations, [])
    }

    func testOwnMessageInTheConversationBeingReadSendsNoRead() {
        let open = channel()
        let (model, calls, reading) = makeModel(with: open)
        reading.conversationIds = [open.id]

        model.onNewSocketMessageReceived(messageWebsocketDTO: created(in: open, by: ownId))

        // A read is numbered when the message arrives, before it is sent; an own message must not start one.
        XCTAssertNil(model.readRequests[open.id])
        XCTAssertEqual(calls.readConversations, [])
        XCTAssertEqual(conversation(model)?.unreadMessagesCount, 0)
    }

    func testOwnMessageDoesNotReplaceAReadThatIsUnderway() async throws {
        let open = channel(unread: 1)
        let (model, calls, _) = makeModel(with: open)
        let gate = NotificationMuteActionTests.Gate()
        calls.readAnswers = [(gate: gate, result: .success)]
        let read = Task { await model.readConversation(id: open.id) }
        try await waitUntilHolding(gate)
        let requestsDuringRead = model.readRequests

        model.onNewSocketMessageReceived(messageWebsocketDTO: created(in: open, by: ownId))
        XCTAssertEqual(model.readRequests, requestsDuringRead, "The own message does not number a read")
        gate.open()
        await read.value

        XCTAssertEqual(conversation(model)?.unreadMessagesCount, 0, "The own message does not make the read outdated")
    }

    func testMessageOfSomeoneElseIsCounted() {
        let open = channel()
        let (model, _, _) = makeModel(with: open)

        model.onNewSocketMessageReceived(messageWebsocketDTO: created(in: open, by: otherId))

        XCTAssertEqual(conversation(model)?.unreadMessagesCount, 1)
    }

    func testMessageWithoutAuthorIsCounted() {
        let open = channel()
        let (model, _, _) = makeModel(with: open)

        model.onNewSocketMessageReceived(messageWebsocketDTO: created(in: open, by: nil))

        XCTAssertEqual(conversation(model)?.unreadMessagesCount, 1)
    }

    func testMessageWithoutAuthorIsCountedWhenNoUserIsKnown() {
        let open = channel()
        let (model, _, _) = makeModel(with: open, userId: nil)

        model.onNewSocketMessageReceived(messageWebsocketDTO: created(in: open, by: nil))

        XCTAssertEqual(conversation(model)?.unreadMessagesCount, 1, "An unknown author is no proof of an own message")
    }
}
