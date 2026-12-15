import Common
import SharedModels
import XCTest
@testable import Messages

/// After muting a conversation the list reloaded, but kept showing the conversation as not muted, because the new
/// conversations compared equal to the old ones. Muting again was the only action the row offered until another
/// change arrived.
@MainActor
final class ConversationListMuteRefreshTests: XCTestCase {

    private func channel(isMuted: Bool) -> Conversation {
        var channel = Channel.mock
        channel.isMuted = isMuted
        return .channel(conversation: channel)
    }

    func testMutingAConversationUpdatesTheList() async {
        let parent = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: MessagesServiceStub())
        parent.allConversations = .done(response: [channel(isMuted: false)])
        let list = ConversationListViewModel(parentViewModel: parent, conversations: [channel(isMuted: false)])

        parent.allConversations = .done(response: [channel(isMuted: true)])

        // The list applies the change in a task of the main actor; yielding lets that task run.
        for _ in 0..<100 where list.channels.first?.isMuted != true {
            await Task.yield()
        }
        XCTAssertEqual(list.channels.first?.isMuted, true)
    }
}
