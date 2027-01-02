import Common
import Foundation
import SharedModels
import XCTest
@testable import Messages

/// Loading messages no longer marks the conversation as read on the server, so the app does it: once for the messages
/// that a conversation opens with, and after a reload that can bring new ones.
@MainActor
final class ConversationOpeningReadTests: XCTestCase {
    private var conversationId: Int64 {
        MessagesServiceStub.conversation.id
    }

    private func makeModel(messages: DataState<[Message]>, readsVisibleMessages: Bool = true) throws -> (ConversationViewModel, ConversationReadCalls) {
        let calls = ConversationReadCalls(before: [], after: [])
        calls.messages = messages
        let model = try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: ConversationReadService(calls: calls),
            skipLoadingData: true,
            isReading: { _ in true },
            currentUserId: { 1 },
            readsVisibleMessages: readsVisibleMessages,
            subscribeToSocket: false)
        return (model, calls)
    }

    func testMessagesAreLoadedWithoutMarkingThemAsRead() {
        let request = MessagesServiceImpl.GetMessagesRequest(courseId: 3, conversationId: 4, page: 0, filter: .init())

        XCTAssertEqual(request.params.filter { $0.name == "markAsRead" }.map(\.value), ["false"])
    }

    func testOpenedConversationIsReadOnceForAllPages() async throws {
        let (model, calls) = try makeModel(messages: .done(response: [Message(id: 70)]))

        await model.loadMessages()
        await model.readTask?.value
        await model.loadEarlierMessages()
        await model.readTask?.value

        XCTAssertEqual(calls.readConversations, [conversationId])
    }

    func testConversationIsReadWhenItsMessagesLoadAfterAFailure() async throws {
        let (model, calls) = try makeModel(messages: .failure(error: UserFacingError(title: "Offline")))

        await model.loadMessages()
        XCTAssertNil(model.readTask, "The user saw no message")
        calls.messages = .done(response: [])
        await model.loadMessages()
        await model.readTask?.value

        XCTAssertEqual(calls.readConversations, [conversationId])
    }

    func testReloadAfterAReconnectReadsTheConversationOnceMore() async throws {
        let (model, calls) = try makeModel(messages: .done(response: []))

        await model.loadMessages()
        await model.readTask?.value
        await model.reconcileLoadedMessages()
        await model.readTask?.value

        XCTAssertEqual(calls.readConversations, [conversationId, conversationId])
    }

    func testFailedReadIsNotShown() async throws {
        let (model, calls) = try makeModel(messages: .done(response: []))
        calls.readAnswers = [(gate: nil, result: .failure(error: UserFacingError(title: "Offline")))]

        await model.loadMessages()
        await model.readTask?.value

        XCTAssertEqual(calls.readConversations, [conversationId])
        XCTAssertFalse(model.showError)
    }

    func testReadIsNotCancelledWhenTheUserLeavesTheConversation() async throws {
        let sent = expectation(description: "The read is sent")
        let gate = NotificationMuteActionTests.Gate()
        var wasCancelled: Bool?
        weak var releasedModel: ConversationViewModel?
        let read: Task<Void, Never>
        do {
            let (model, calls) = try makeModel(messages: .done(response: []))
            calls.onRead = {
                sent.fulfill()
                await gate.pass()
                wasCancelled = Task.isCancelled
            }
            await model.loadMessages()
            read = try XCTUnwrap(model.readTask)
            await fulfillment(of: [sent], timeout: 30)
            releasedModel = model
        }

        XCTAssertNil(releasedModel, "The read does not keep the model")
        gate.open()
        await read.value

        XCTAssertFalse(try XCTUnwrap(wasCancelled))
    }

    func testHelperModelOfAThreadDoesNotRead() async throws {
        let (model, calls) = try makeModel(messages: .done(response: []), readsVisibleMessages: false)

        await model.loadMessages()

        XCTAssertNil(model.readTask)
        XCTAssertEqual(calls.readConversations, [])
    }
}
