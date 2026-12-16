import Common
import SharedModels
import XCTest
@testable import Messages

/// The list of conversations follows its filter and the conversations that the parent view model loads.
@MainActor
final class ConversationListViewModelTests: XCTestCase {
    private func channel(_ id: Int64, unread: Int = 0) -> Conversation {
        var channel = Channel(id: id)
        channel.unreadMessagesCount = unread
        channel.isCourseWide = true
        return Conversation(conversation: channel)!
    }

    private func model(_ conversations: [Conversation],
                       unresolved: [Int64] = []) -> ConversationListViewModel {
        var service = DraftMessagesService(answer: { _ in .loading })
        service.unresolvedChannelIds = .done(response: unresolved)
        let parent = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: service)
        return ConversationListViewModel(parentViewModel: parent, conversations: conversations, messagesService: service)
    }

    func testFilterShowsOnlyTheMatchingConversations() {
        let model = model([channel(1, unread: 2), channel(2), channel(3, unread: 1)])
        XCTAssertEqual(model.channels.map(\.id), [2])
        XCTAssertEqual(model.unreadConversations.map(\.id), [1, 3])

        model.filter = .unread

        XCTAssertEqual(model.channels.map(\.id), [])
        XCTAssertEqual(model.unreadConversations.map(\.id), [1, 3])
    }

    func testFilterFallsBackToAllWhenNothingMatchesAnymore() {
        let model = model([channel(1), channel(2)])

        model.filter = .unread

        XCTAssertEqual(model.filter, .all)
        XCTAssertEqual(model.channels.map(\.id), [1, 2])
    }

    func testUnresolvedFilterLoadsTheUnresolvedChannels() async {
        let model = model([channel(1), channel(2)], unresolved: [2])

        model.filter = .unresolved
        await waitUntil("unresolved channels are shown") { [model] in model.channels.map(\.id) == [2] }

        XCTAssertEqual(model.filter, .unresolved)
        XCTAssertFalse(model.allChannelsResolved)
    }

    func testConversationsThatTheParentLoadsAreShown() async {
        let model = model([channel(1)])

        model.parentViewModel.allConversations = .done(response: [channel(1), channel(3)])
        await waitUntil("loaded conversations are shown") { [model] in model.channels.map(\.id) == [1, 3] }

        XCTAssertEqual(model.conversations.map(\.id), [1, 3])
    }
}
