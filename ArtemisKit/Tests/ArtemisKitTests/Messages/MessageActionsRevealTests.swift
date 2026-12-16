import XCTest
@testable import Messages

/// The actions menu of a selected message is brought into view only while its message is still selected.
@MainActor
final class MessageActionsRevealTests: XCTestCase {
    private func makeViewModel() throws -> ConversationViewModel {
        ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: try MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            skipLoadingData: true
        )
    }

    func testMenuOfTheSelectedMessageIsRevealed() throws {
        let viewModel = try makeViewModel()
        viewModel.selectedMessageId = 7

        viewModel.messageActionsDidAppear(for: 7)

        XCTAssertEqual(viewModel.messageToRevealActionsOf, 7)
    }

    func testMenuOfAMessageThatIsNotSelectedAnymoreIsNotRevealed() throws {
        let viewModel = try makeViewModel()
        viewModel.selectedMessageId = 7
        viewModel.selectedMessageId = 8

        viewModel.messageActionsDidAppear(for: 7)

        XCTAssertNil(viewModel.messageToRevealActionsOf)
    }

    func testDeselectingDropsAPendingReveal() throws {
        let viewModel = try makeViewModel()
        viewModel.selectedMessageId = 7
        viewModel.messageActionsDidAppear(for: 7)

        viewModel.selectedMessageId = nil

        XCTAssertNil(viewModel.messageToRevealActionsOf)
    }
}
