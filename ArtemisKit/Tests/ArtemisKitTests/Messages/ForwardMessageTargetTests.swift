import Common
import SharedModels
import SwiftUI
import XCTest
@testable import Messages

/// A message is forwarded only to a conversation that the user may post in. The server rejects the others, so they are
/// neither offered nor preselected.
@MainActor
final class ForwardMessageTargetTests: XCTestCase {

    private func channel(id: Int64, isArchived: Bool = false, isAnnouncement: Bool = false, hasModerationRights: Bool = false) -> Conversation {
        var channel = Channel(id: id)
        channel.name = "channel-\(id)"
        channel.isArchived = isArchived
        channel.isAnnouncementChannel = isAnnouncement
        channel.hasChannelModerationRights = hasModerationRights
        return .channel(conversation: channel)
    }

    private func makeActions(in conversation: Conversation, offering conversations: [Conversation]) throws -> MessageActionsViewModel {
        let calls = ConversationReadCalls(before: conversations, after: conversations)
        let conversationViewModel = ConversationViewModel(course: MessagesServiceStub.course,
                                                          conversation: conversation,
                                                          messagesRepository: try MessagesRepository(inMemory: true),
                                                          messagesService: ConversationReadService(calls: calls),
                                                          skipLoadingData: true)
        return MessageActionsViewModel(conversationViewModel: conversationViewModel,
                                       message: .constant(.done(response: Message(id: 42))))
    }

    func testPostingRuleOfTheServer() {
        XCTAssertTrue(channel(id: 1).isAllowedToPost)
        XCTAssertTrue(Conversation.oneToOneChat(conversation: OneToOneChat(id: 2)).isAllowedToPost)
        XCTAssertFalse(channel(id: 3, isArchived: true).isAllowedToPost, "Nobody posts in an archived channel")
        XCTAssertFalse(channel(id: 4, isArchived: true, hasModerationRights: true).isAllowedToPost)
        XCTAssertFalse(channel(id: 5, isAnnouncement: true).isAllowedToPost, "Only moderators post announcements")
        XCTAssertTrue(channel(id: 6, isAnnouncement: true, hasModerationRights: true).isAllowedToPost)
    }

    func testTheTargetsAreTheConversationsTheUserMayPostIn() async throws {
        let open = channel(id: 1)
        let archived = channel(id: 2, isArchived: true)
        let announcement = channel(id: 3, isAnnouncement: true)
        let actions = try makeActions(in: open, offering: [open, archived, announcement])

        await actions.loadConversations()

        XCTAssertEqual(actions.allConversations.value?.map(\.id), [1])
    }

    func testTheConversationOfTheMessageIsPreselectedWhenTheUserMayPostInIt() throws {
        let open = channel(id: 1)
        let actions = try makeActions(in: open, offering: [open])

        actions.preselectCurrentConversation()

        XCTAssertEqual(actions.selectedConversation?.id, 1)
        XCTAssertTrue(actions.canForward)
    }

    func testAnAnnouncementOfAStudentIsNotPreselected() throws {
        let announcement = channel(id: 3, isAnnouncement: true)
        let actions = try makeActions(in: announcement, offering: [announcement])
        actions.selectedConversation = announcement

        actions.preselectCurrentConversation()

        XCTAssertNil(actions.selectedConversation, "The student has to pick a conversation they may post in")
        XCTAssertFalse(actions.canForward, "Sending without a target would do nothing")
    }
}
