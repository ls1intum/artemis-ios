import Common
import Navigation
import SharedModels
import XCTest
@testable import Messages

/// The websocket updates of an open thread arrive on a stream and are applied on the main actor.
@MainActor
final class ThreadPathSocketTests: XCTestCase {
    private let path = ThreadPath(postId: 51,
                                  conversation: Conversation(conversation: Channel(id: 275))!,
                                  coursePath: CoursePath(id: 3))

    private func message(id: Int64, content: String, in conversationId: Int64) -> Message {
        var message = Message(id: id)
        message.content = content
        message.conversation = Conversation(conversation: Channel(id: conversationId))
        return message
    }

    private func viewModel() async -> ThreadPathViewModel {
        let model = ThreadPathViewModel(path: path, loader: { _, _, _ in .done(response: Message(id: 51)) },
                                        subscribeToSocket: false)
        await model.loadMessage()
        return model
    }

    func testUpdateOfTheShownMessageIsApplied() async {
        let model = await viewModel()
        let (stream, continuation) = AsyncStream.makeStream(of: MessageWebsocketDTO.self)

        model.listen(to: stream)
        continuation.yield(MessageWebsocketDTO(post: message(id: 51, content: "edited", in: 275), action: .update, notification: nil))
        continuation.finish()
        await model.socketTask?.value

        XCTAssertEqual(model.message.value?.content, "edited")
    }

    func testUpdateOfAnotherConversationIsIgnored() async {
        let model = await viewModel()
        let (stream, continuation) = AsyncStream.makeStream(of: MessageWebsocketDTO.self)

        model.listen(to: stream)
        continuation.yield(MessageWebsocketDTO(post: message(id: 51, content: "edited", in: 276), action: .update, notification: nil))
        continuation.finish()
        await model.socketTask?.value

        XCTAssertNil(model.message.value?.content)
    }

    func testDeletionOfTheShownMessageMakesItUnavailable() async {
        let model = await viewModel()
        let (stream, continuation) = AsyncStream.makeStream(of: MessageWebsocketDTO.self)

        model.listen(to: stream)
        continuation.yield(MessageWebsocketDTO(post: message(id: 51, content: "", in: 275), action: .delete, notification: nil))
        continuation.finish()
        await model.socketTask?.value

        XCTAssertTrue(model.message.isMessageUnavailable)
    }
}
