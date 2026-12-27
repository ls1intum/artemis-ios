import SharedModels
import XCTest
@testable import Messages

/// A forwarded message names the channel it comes from. For a chat it says only what kind of chat it was.
@MainActor
final class ForwardedMessageSourceTests: XCTestCase {
    private func source(_ conversation: Conversation?) -> String? {
        var message = Message(id: 1)
        message.conversation = conversation
        return ForwardedMessageCell(message: message).forwardedFrom
    }

    func testChannelIsNamed() {
        var channel = Channel(id: 1)
        channel.name = "general"

        XCTAssertEqual(source(.channel(conversation: channel)), "Forwarded from #general")
    }

    func testDirectMessageDoesNotNameTheOtherUser() {
        XCTAssertEqual(source(.oneToOneChat(conversation: OneToOneChat(id: 1))), "Forwarded from a direct message")
    }

    func testGroupMessageDoesNotNameTheGroup() {
        var group = GroupChat(id: 1)
        group.name = "Lorem ipsum"

        XCTAssertEqual(source(.groupChat(conversation: group)), "Forwarded from a group message")
    }

    func testReplyOfADirectMessageIsNamedLikeTheMessage() {
        var parent = Message(id: 1)
        parent.conversation = .oneToOneChat(conversation: OneToOneChat(id: 1))
        var answer = AnswerMessage(id: 2)
        answer.post = parent

        XCTAssertEqual(ForwardedMessageCell(message: answer).forwardedFrom, "Forwarded from a direct message")
    }

    func testMessageWithoutConversationHasNoSource() {
        XCTAssertNil(source(nil))
    }
}
