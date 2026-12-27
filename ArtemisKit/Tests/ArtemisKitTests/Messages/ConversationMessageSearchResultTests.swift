import SharedModels
import XCTest
@testable import Messages

/// The thread of a search result shows the conversation that was searched.
@MainActor
final class ConversationMessageSearchResultTests: XCTestCase {
    func testThreadGetsTheCompleteConversation() throws {
        var otherUser = ConversationUser(id: 2)
        otherUser.name = "Lorem Ipsum"
        otherUser.isRequestingUser = false
        var chat = OneToOneChat(id: 1)
        chat.members = [otherUser]
        let view = ConversationMessageSearchView(viewModel: ConversationMessageSearchViewModel(
            course: MessagesServiceStub.course,
            conversation: .oneToOneChat(conversation: chat),
            messagesService: MessagesServiceStub()))
        var result = Message(id: 3)
        result.author = otherUser
        result.creationDate = .now
        // The server sends the conversation of a result without its members.
        result.conversation = .oneToOneChat(conversation: OneToOneChat(id: 1))

        let preview = try XCTUnwrap(view.preview(of: result))

        XCTAssertEqual(preview.conversation.baseConversation.conversationName, "Lorem Ipsum")
        XCTAssertEqual(preview.threadId, 3)
    }

    func testResultWithoutAuthorIsLeftOut() {
        let view = ConversationMessageSearchView(viewModel: ConversationMessageSearchViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesService: MessagesServiceStub()))

        XCTAssertNil(view.preview(of: Message(id: 3)))
    }
}
