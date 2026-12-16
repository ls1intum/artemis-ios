import Common
import SharedModels
import XCTest
@testable import Messages

/// The list shows all conversations with unread messages in a section at the top, like Slack does, and removes them from
/// their other sections. Muted conversations never count as unread and stay in their section, after the others.
@MainActor
final class ConversationListOrderTests: XCTestCase {
    private func channel(_ id: Int64, unread: Int = 0, muted: Bool = false, favorite: Bool = false, hidden: Bool = false,
                         subType: ChannelSubType = .general, lastMessage: TimeInterval = 0) -> Conversation {
        var channel = Channel(id: id)
        channel.unreadMessagesCount = unread
        channel.isMuted = muted
        channel.isFavorite = favorite
        channel.isHidden = hidden
        channel.subType = subType
        channel.lastMessageDate = Date(timeIntervalSince1970: lastMessage)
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

    func testUnreadConversationsAreSortedByFavoriteThenTypeThenRecency() {
        let model = model([
            channel(1, unread: 1, lastMessage: 100),
            groupChat(2, unread: 1, lastMessage: 900),
            directChat(3, unread: 1, lastMessage: 100),
            directChat(4, unread: 1, lastMessage: 200),
            channel(5, unread: 1, lastMessage: 300),
            channel(6, unread: 1, favorite: true),
            groupChat(7, unread: 1, favorite: true),
            directChat(8)
        ])

        XCTAssertEqual(model.unreadConversations.map(\.id), [7, 6, 4, 3, 2, 5, 1])
    }

    func testConversationsWithTheSameDateAreOrderedById() {
        let model = model([channel(9, unread: 1), channel(3, unread: 1), channel(5, unread: 1)])

        XCTAssertEqual(model.unreadConversations.map(\.id), [3, 5, 9])
    }

    func testUnreadConversationsLeaveTheirOwnSections() {
        let model = model([
            directChat(1, unread: 2), directChat(2), groupChat(3, unread: 1), groupChat(4),
            channel(5, unread: 1), channel(6), channel(7, unread: 3, subType: .exercise), channel(8, subType: .exercise)
        ])

        XCTAssertEqual(model.unreadConversations.map(\.id), [1, 3, 5, 7])
        XCTAssertEqual(model.oneToOneChats.map(\.id), [2])
        XCTAssertEqual(model.groupChats.map(\.id), [4])
        XCTAssertEqual(model.channels.map(\.id), [6])
        XCTAssertEqual(model.exercises.map(\.id), [8])
    }

    func testUnreadConversationsAreRemovedFromFavorites() {
        let model = model([channel(1, unread: 1, favorite: true), channel(2, favorite: true)])

        XCTAssertEqual(model.unreadConversations.map(\.id), [1])
        XCTAssertEqual(model.favoriteConversations.map(\.id), [2])
    }

    func testArchivedConversationsAreNotShownAsUnread() {
        let model = model([groupChat(1, unread: 3, hidden: true), channel(2, unread: 1, hidden: true)])

        XCTAssertEqual(model.unreadConversations.map(\.id), [])
        XCTAssertEqual(model.hiddenConversations.map(\.id), [1, 2])
    }

    func testMutedConversationWithUnreadMessagesStaysInItsSectionAfterTheOthers() {
        let model = model([channel(1, unread: 4, muted: true), channel(2), channel(3, unread: 1)])

        XCTAssertEqual(model.unreadConversations.map(\.id), [3])
        XCTAssertEqual(model.channels.map(\.id), [2, 1])
    }

    func testChannelWithoutUnreadMessagesStaysInItsSection() {
        let model = model([channel(1), channel(2, unread: 1)])

        XCTAssertEqual(model.channels.map(\.id), [1])
    }

    func testUnreadFilterKeepsTheUnreadSection() {
        let model = model([directChat(1, unread: 1), directChat(2), channel(3, unread: 1), channel(4)])

        model.filter = .unread

        XCTAssertEqual(model.unreadConversations.map(\.id), [1, 3])
        XCTAssertEqual(model.channels.map(\.id), [])
    }

    func testMutedLastKeepsTheGivenOrderWithinEachGroup() {
        let conversations = [channel(1), channel(2, muted: true), channel(3), channel(4, muted: true)].map(\.baseConversation)

        XCTAssertEqual(ConversationListOrder.mutedLast(conversations).map(\.id), [1, 3, 2, 4])
    }
}
