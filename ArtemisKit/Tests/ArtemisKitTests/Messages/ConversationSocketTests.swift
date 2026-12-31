import SharedModels
import XCTest
@testable import Messages

/// The websocket updates of an open conversation arrive on a stream and are applied on the main actor.
@MainActor
final class ConversationSocketTests: XCTestCase {
    private func viewModel() throws -> ConversationViewModel {
        try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            skipLoadingData: true)
    }

    private func message(id: Int64, in conversationId: Int64) -> Message {
        var message = Message(id: id)
        message.content = "pushed"
        message.conversation = Conversation.oneToOneChat(conversation: OneToOneChat(id: conversationId))
        return message
    }

    private func answer(id: Int64, isSaved: Bool) -> AnswerMessage {
        var answer = AnswerMessage(id: id)
        answer.isSaved = isSaved
        return answer
    }

    private func deliver(_ dto: MessageWebsocketDTO, to model: ConversationViewModel) async {
        let (stream, continuation) = AsyncStream.makeStream(of: MessageWebsocketDTO.self)
        model.listen(to: stream)
        continuation.yield(dto)
        continuation.finish()
        await model.socketTask?.value
    }

    func testNewMessageOfTheConversationIsInserted() async throws {
        let model = try viewModel()

        await deliver(.init(post: message(id: 70, in: MessagesServiceStub.conversation.id), action: .create, notification: nil), to: model)

        XCTAssertTrue(model.messages.contains(.of(id: 70)))
    }

    func testNewMessageOfAnotherConversationIsIgnored() async throws {
        let model = try viewModel()

        await deliver(.init(post: message(id: 70, in: MessagesServiceStub.conversation.id + 1), action: .create, notification: nil), to: model)

        XCTAssertFalse(model.messages.contains(.of(id: 70)))
    }

    func testUpdateKeepsTheBookmarksOfThisUser() async throws {
        let model = try viewModel()
        var shown = message(id: 70, in: MessagesServiceStub.conversation.id)
        shown.isSaved = true
        shown.answers = [answer(id: 80, isSaved: true), answer(id: 81, isSaved: false)]
        model.messages = [.message(shown)]
        // The server sends one update to all users, so its bookmarks are not the ones of this user.
        var update = message(id: 70, in: MessagesServiceStub.conversation.id)
        update.content = "edited"
        update.isSaved = false
        update.answers = [answer(id: 80, isSaved: false), answer(id: 81, isSaved: true), answer(id: 82, isSaved: false)]

        await deliver(.init(post: update, action: .update, notification: nil), to: model)

        let updated = model.messages.first { $0.id == 70 }?.rawValue
        XCTAssertEqual(updated?.content, "edited")
        XCTAssertEqual(updated?.isSaved, true)
        XCTAssertEqual(updated?.answers?.map(\.isSaved), [true, false, false])
    }

    func testOwnSentMessageIsInsertedWithoutTheWebsocket() async throws {
        let model = try viewModel()
        let ownMessage = message(id: 71, in: MessagesServiceStub.conversation.id)

        // The model starts listening in a task, so post until it has. Inserting the same message again changes nothing.
        let sender = Task {
            while !Task.isCancelled {
                NotificationCenter.default.post(name: .newMessageSent, object: nil, userInfo: ["message": ownMessage])
                await Task.yield()
            }
        }
        await waitUntil("own message is shown") { [model] in model.messages.contains(.of(id: 71)) }
        sender.cancel()

        XCTAssertTrue(model.messages.contains(.of(id: 71)))
    }

    func testListeningAgainEndsTheEarlierSubscription() async throws {
        let model = try viewModel()
        let (earlier, earlierContinuation) = AsyncStream.makeStream(of: MessageWebsocketDTO.self)
        model.listen(to: earlier)
        let earlierTask = model.socketTask

        model.listen(to: AsyncStream.makeStream(of: MessageWebsocketDTO.self).stream)
        await earlierTask?.value

        XCTAssertEqual(earlierTask?.isCancelled, true)
        earlierContinuation.finish()
    }
}
