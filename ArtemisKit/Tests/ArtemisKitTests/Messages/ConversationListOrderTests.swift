import Common
import SharedModels
import XCTest
@testable import Messages

/// The list shows unread direct and group chats in a section at the top, like the web client, and lists the unread
/// conversations of every other section first. Muted conversations never count as unread.
@MainActor
final class ConversationListOrderTests: XCTestCase {
    private func channel(_ id: Int64, unread: Int = 0, muted: Bool = false, subType: ChannelSubType = .general) -> Conversation {
        var channel = Channel(id: id)
        channel.unreadMessagesCount = unread
        channel.isMuted = muted
        channel.subType = subType
        return Conversation(conversation: channel)!
    }

    private func directChat(_ id: Int64, unread: Int = 0, favorite: Bool = false, lastMessage: TimeInterval = 0) -> Conversation {
        var chat = OneToOneChat(id: id)
        chat.unreadMessagesCount = unread
        chat.isFavorite = favorite
        chat.lastMessageDate = Date(timeIntervalSince1970: lastMessage)
        return Conversation(conversation: chat)!
    }

    private func groupChat(_ id: Int64, unread: Int = 0, favorite: Bool = false, hidden: Bool = false,
                           lastMessage: TimeInterval = 0) -> Conversation {
        var chat = GroupChat(id: id)
        chat.unreadMessagesCount = unread
        chat.isFavorite = favorite
        chat.isHidden = hidden
        chat.lastMessageDate = Date(timeIntervalSince1970: lastMessage)
        return Conversation(conversation: chat)!
    }

    private func model(_ conversations: [Conversation]) -> ConversationListViewModel {
        let service = DraftMessagesService(answer: { _ in .loading })
        let parent = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: service)
        return ConversationListViewModel(parentViewModel: parent, conversations: conversations, messagesService: service)
    }

    func testUnreadChatsAreSortedByFavoriteThenTypeThenRecency() {
        let model = model([
            groupChat(1, unread: 1, lastMessage: 900),
            directChat(2, unread: 1, lastMessage: 100),
            directChat(3, unread: 1, lastMessage: 200),
            groupChat(4, unread: 1, favorite: true),
            directChat(5)
        ])

        XCTAssertEqual(model.unreadChats.map(\.id), [4, 3, 2, 1])
    }

    func testUnreadChatsLeaveTheirOwnSections() {
        let model = model([directChat(1, unread: 2), directChat(2), groupChat(3, unread: 1), groupChat(4)])

        XCTAssertEqual(model.unreadChats.map(\.id), [1, 3])
        XCTAssertEqual(model.oneToOneChats.map(\.id), [2])
        XCTAssertEqual(model.groupChats.map(\.id), [4])
    }

    func testUnreadChatsAreRemovedFromFavorites() {
        let model = model([directChat(1, unread: 1, favorite: true), directChat(2, favorite: true)])

        XCTAssertEqual(model.favoriteConversations.map(\.id), [2])
    }

    func testHiddenChatsAreNotShownAsUnread() {
        let model = model([groupChat(1, unread: 3, hidden: true)])

        XCTAssertEqual(model.unreadChats.map(\.id), [])
        XCTAssertEqual(model.hiddenConversations.map(\.id), [1])
    }

    func testUnreadChannelsComeFirstInTheirSection() {
        let model = model([
            channel(1), channel(2, unread: 1), channel(3),
            channel(4, unread: 5, subType: .exercise), channel(5, subType: .exercise)
        ])

        XCTAssertEqual(model.channels.map(\.id), [2, 1, 3])
        XCTAssertEqual(model.exercises.map(\.id), [4, 5])
        XCTAssertEqual(model.unreadChats.map(\.id), [], "Channels stay in their sections")
    }

    func testMutedConversationsAreNeverUnreadAndComeLast() {
        let model = model([channel(1, unread: 4, muted: true), channel(2), channel(3, unread: 1)])

        XCTAssertEqual(model.channels.map(\.id), [3, 2, 1])
    }

    func testFilterAppliesToTheUnreadSection() {
        let model = model([directChat(1, unread: 1), directChat(2), channel(3, unread: 1)])

        model.filter = .unread

        XCTAssertEqual(model.unreadChats.map(\.id), [1])
        XCTAssertEqual(model.oneToOneChats.map(\.id), [])
    }

    func testOrderKeepsTheGivenOrderWithinEachGroup() {
        let conversations = [channel(1), channel(2, unread: 1), channel(3, muted: true), channel(4, unread: 2), channel(5)]
            .map(\.baseConversation)

        XCTAssertEqual(ConversationListOrder.unreadFirst(conversations).map(\.id), [2, 4, 1, 5, 3])
    }
}
