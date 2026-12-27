import Navigation
import Observation
import SharedModels
import SwiftUI
import XCTest
@testable import Messages

/// An open conversation follows the membership changes that the server sends: it is replaced when it changes, for
/// example when it is archived, and it ends when the user no longer belongs to it.
@MainActor
final class ConversationMembershipTests: XCTestCase {
    private func viewModel(in conversation: Conversation) throws -> ConversationViewModel {
        try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            skipLoadingData: true)
    }

    private func channel(id: Int64, isArchived: Bool = false) -> Conversation {
        var channel = Channel(id: id)
        channel.name = "channel-\(id)"
        channel.isArchived = isArchived
        return .channel(conversation: channel)
    }

    private func deliver(_ changes: [ConversationWebsocketDTO], to model: ConversationViewModel) async {
        let (stream, continuation) = AsyncStream.makeStream(of: ConversationWebsocketDTO.self)
        model.listen(toMembershipChanges: stream)
        changes.forEach { continuation.yield($0) }
        continuation.finish()
        await model.membershipTask?.value
    }

    func testArchivingTheOpenChannelStopsPosting() async throws {
        let model = try viewModel(in: channel(id: 7))
        XCTAssertTrue(model.isAllowedToPost)

        await deliver([.init(conversation: channel(id: 7, isArchived: true), action: .update)], to: model)

        XCTAssertFalse(model.isAllowedToPost, "The composer must not stay in an archived channel")
        XCTAssertFalse(model.isMembershipEnded)
    }

    func testArchivingTheOpenChannelUpdatesTheComposer() async throws {
        let model = try viewModel(in: channel(id: 7))
        // Only the main thread writes the flag; Observation calls `onChange` synchronously during the update.
        nonisolated(unsafe) var hasChanged = false
        // The composer is shown by a view that observes the model, so the change must reach observers.
        withObservationTracking {
            _ = model.isAllowedToPost
        } onChange: {
            hasChanged = true
        }

        await deliver([.init(conversation: channel(id: 7, isArchived: true), action: .update)], to: model)

        XCTAssertTrue(hasChanged, "The composer must disappear once the channel is archived")
    }

    func testArchivingTheOpenChannelUpdatesTheReplyComposerOfAThread() async throws {
        let model = try viewModel(in: channel(id: 7))
        // Only the main thread writes the flag; Observation calls `onChange` synchronously during the update.
        nonisolated(unsafe) var hasChanged = false
        // The thread view decides about its reply composer from the archived state of the conversation itself.
        withObservationTracking {
            _ = (model.conversation.baseConversation as? Channel)?.isArchived
        } onChange: {
            hasChanged = true
        }

        await deliver([.init(conversation: channel(id: 7, isArchived: true), action: .update)], to: model)

        XCTAssertTrue(hasChanged, "The reply composer must disappear once the channel is archived")
    }

    func testUnarchivingTheOpenChannelAllowsPostingAgain() async throws {
        let model = try viewModel(in: channel(id: 7, isArchived: true))

        await deliver([.init(conversation: channel(id: 7), action: .update)], to: model)

        XCTAssertTrue(model.isAllowedToPost)
    }

    func testRemovalFromTheOpenConversationEndsTheMembership() async throws {
        let model = try viewModel(in: channel(id: 7))

        await deliver([.init(conversation: channel(id: 7), action: .delete)], to: model)

        XCTAssertTrue(model.isMembershipEnded)
    }

    func testChangesOfOtherConversationsAreIgnored() async throws {
        let model = try viewModel(in: channel(id: 7))

        await deliver([
            .init(conversation: channel(id: 8, isArchived: true), action: .update),
            .init(conversation: channel(id: 8), action: .delete)
        ], to: model)

        XCTAssertTrue(model.isAllowedToPost)
        XCTAssertFalse(model.isMembershipEnded)
    }

    /// A conversation compares equal across role changes, so the info sheet learns from this count that its members
    /// have to be loaded again.
    func testEveryUpdateOfTheOpenConversationIsCounted() async throws {
        let model = try viewModel(in: channel(id: 7))

        await deliver([
            .init(conversation: channel(id: 7), action: .update),
            .init(conversation: channel(id: 8), action: .update),
            .init(conversation: channel(id: 7), action: .newMessage),
            .init(conversation: channel(id: 7), action: .update)
        ], to: model)

        XCTAssertEqual(model.membershipRevision, 2)
    }

    func testANewMessageDoesNotReplaceTheConversation() async throws {
        let model = try viewModel(in: channel(id: 7))

        await deliver([.init(conversation: channel(id: 7, isArchived: true), action: .newMessage)], to: model)

        XCTAssertTrue(model.isAllowedToPost, "A new message carries only the unread state, not the conversation")
    }
}

// MARK: Closing

extension ConversationMembershipTests {
    /// The modifier that the conversation and the thread views use, hosted with the navigation of an open conversation.
    private func host(_ model: ConversationViewModel, in navigation: NavigationController) throws -> UIWindow {
        let content = Color.clear.closesWhenMembershipEnds(of: model).environment(navigation)
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIHostingController(rootView: content)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        return window
    }

    private func openConversationWithThread() -> NavigationController {
        let navigation = NavigationController()
        navigation.goToCourseConversation(courseId: MessagesServiceStub.course.id, conversationId: 7)
        navigation.goToThread(for: 21, in: channel(id: 7), courseId: MessagesServiceStub.course.id)
        return navigation
    }

    func testRemovalClosesTheConversationAndItsThread() async throws {
        let model = try viewModel(in: channel(id: 7))
        let navigation = openConversationWithThread()
        let window = try host(model, in: navigation)
        defer { window.isHidden = true }

        await deliver([.init(conversation: channel(id: 7), action: .delete)], to: model)
        await waitUntil("the conversation closes") { navigation.selectedPath == nil }

        XCTAssertTrue(navigation.tabPath.isEmpty, "Its thread must not stay open")
    }

    func testAThreadOpenedAfterTheRemovalClosesAtOnce() async throws {
        let model = try viewModel(in: channel(id: 7))
        await deliver([.init(conversation: channel(id: 7), action: .delete)], to: model)
        let navigation = openConversationWithThread()

        let window = try host(model, in: navigation)
        defer { window.isHidden = true }

        await waitUntil("the conversation closes") { navigation.selectedPath == nil }
    }
}
