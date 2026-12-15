import Common
import SharedModels
import XCTest
@testable import Messages

/// A new message raised the unread count of every conversation in the list, including muted ones, which the server does
/// not count. Muted conversations then showed a badge until the next reload.
@MainActor
final class MutedConversationUnreadTests: XCTestCase {

    private let newMessageDate = Date(timeIntervalSince1970: 1_704_710_000)

    private func viewModel(with channel: Channel) -> MessagesAvailableViewModel {
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: MessagesServiceStub())
        model.allConversations = .done(response: [.channel(conversation: channel)])
        return model
    }

    private func channel(isMuted: Bool) -> Channel {
        var channel = Channel.mock
        channel.isMuted = isMuted
        channel.unreadMessagesCount = 0
        return channel
    }

    private func newMessage(in channel: Channel) -> Conversation {
        var channel = channel
        channel.lastMessageDate = newMessageDate
        return .channel(conversation: channel)
    }

    func testNewMessageInMutedConversationIsNotCountedAsUnread() {
        let muted = channel(isMuted: true)
        let model = viewModel(with: muted)

        model.handleNewMessage(conversationWithNewMessage: newMessage(in: muted))

        let conversation = model.allConversations.value?.first?.baseConversation
        XCTAssertEqual(conversation?.unreadMessagesCount, 0)
        XCTAssertEqual(conversation?.lastMessageDate, newMessageDate)
    }

    func testNewMessageInConversationThatIsNotMutedIsCountedAsUnread() {
        let unmuted = channel(isMuted: false)
        let model = viewModel(with: unmuted)

        model.handleNewMessage(conversationWithNewMessage: newMessage(in: unmuted))

        let conversation = model.allConversations.value?.first?.baseConversation
        XCTAssertEqual(conversation?.unreadMessagesCount, 1)
        XCTAssertEqual(conversation?.lastMessageDate, newMessageDate)
    }
}
