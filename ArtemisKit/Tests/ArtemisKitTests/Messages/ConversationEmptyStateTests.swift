import RswiftResources
import SharedModels
import XCTest
@testable import Messages

/// An empty conversation invites the user to write the first message only where the user may post.
@MainActor
final class ConversationEmptyStateTests: XCTestCase {
    private func makeViewModel(isAnnouncementChannel: Bool = false,
                               isArchived: Bool = false,
                               hasModerationRights: Bool = false) throws -> ConversationViewModel {
        var channel = Channel(id: 1)
        channel.isAnnouncementChannel = isAnnouncementChannel
        channel.isArchived = isArchived
        channel.hasChannelModerationRights = hasModerationRights
        return ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: .channel(conversation: channel),
            messagesRepository: try MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            skipLoadingData: true
        )
    }

    func testAChannelInvitesToWriteTheFirstMessage() throws {
        let viewModel = try makeViewModel()

        XCTAssertEqual(viewModel.emptyStateDescription, R.string.localizable.noMessagesDescription())
    }

    func testAnAnnouncementChannelDoesNotInviteAStudentToWrite() throws {
        let viewModel = try makeViewModel(isAnnouncementChannel: true)

        XCTAssertNil(viewModel.emptyStateDescription)
    }

    func testAnAnnouncementChannelInvitesItsModeratorsToWrite() throws {
        let viewModel = try makeViewModel(isAnnouncementChannel: true, hasModerationRights: true)

        XCTAssertEqual(viewModel.emptyStateDescription, R.string.localizable.noMessagesDescription())
    }

    func testAnArchivedChannelDoesNotInviteToWrite() throws {
        let viewModel = try makeViewModel(isArchived: true)

        XCTAssertNil(viewModel.emptyStateDescription)
    }

    func testAFilterThatMatchesNothingSaysSoWhetherOrNotTheUserMayPost() throws {
        let viewModel = try makeViewModel(isAnnouncementChannel: true)
        viewModel.filter.selectedFilter = MessageRequestFilter().filters[0].name

        XCTAssertEqual(viewModel.emptyStateDescription, R.string.localizable.noMatchingMessages())
    }
}
