import Common
import Navigation
import SharedModels
import XCTest
@testable import Messages

/// Opening a deleted message (from a notification, for example) showed a connection error with a Retry button that
/// could never succeed, and deleting the open message left an endless spinner.
@MainActor
final class UnavailableMessageTests: XCTestCase {

    private let path = ThreadPath(postId: 51,
                                  conversation: Conversation(conversation: Channel(id: 275))!,
                                  coursePath: CoursePath(id: 3))

    private func viewModel(loading result: @escaping () async -> DataState<Message>) -> ThreadPathViewModel {
        ThreadPathViewModel(path: path, loader: { _, _, _ in await result() }, subscribeToSocket: false)
    }

    // MARK: - Service mapping

    func testEmptySearchResultIsUnavailable() {
        XCTAssertTrue(MessagesServiceImpl.message(withId: 51, in: []).isMessageUnavailable)
    }

    func testOtherMessageInResultIsUnavailable() {
        XCTAssertTrue(MessagesServiceImpl.message(withId: 51, in: [Message(id: 52)]).isMessageUnavailable)
    }

    func testMatchingMessageIsReturned() {
        XCTAssertEqual(MessagesServiceImpl.message(withId: 51, in: [Message(id: 52), Message(id: 51)]).value?.id, 51)
    }

    // MARK: - View model

    func testDeletedMessageIsUnavailable() async {
        let model = viewModel { .failure(error: .messageUnavailable) }
        await model.loadMessage()
        XCTAssertTrue(model.message.isMessageUnavailable)
    }

    func testNetworkFailureIsNotUnavailable() async {
        let model = viewModel { .failure(error: UserFacingError(title: "offline")) }
        await model.loadMessage()
        XCTAssertFalse(model.message.isMessageUnavailable)
    }

    func testDeletionWhileOpenMakesMessageUnavailable() async {
        let model = viewModel { .done(response: Message(id: 51)) }
        await model.loadMessage()
        model.handle(MessageWebsocketDTO(post: Message(id: 51), action: .delete, notification: nil))
        XCTAssertTrue(model.message.isMessageUnavailable)
    }

    func testDeletionOfAnotherMessageIsIgnored() async {
        let model = viewModel { .done(response: Message(id: 51)) }
        await model.loadMessage()
        model.handle(MessageWebsocketDTO(post: Message(id: 99), action: .delete, notification: nil))
        XCTAssertEqual(model.message.value?.id, 51)
    }

    func testLoadFinishingAfterDeletionDoesNotRestoreMessage() async {
        let gate = AsyncStream<Void>.makeStream()
        let entered = AsyncStream<Void>.makeStream()
        let model = viewModel {
            entered.continuation.yield()
            for await _ in gate.stream { break }
            return .done(response: Message(id: 51))
        }
        let loading = Task { await model.loadMessage() }
        for await _ in entered.stream { break }
        model.handle(MessageWebsocketDTO(post: Message(id: 51), action: .delete, notification: nil))
        gate.continuation.yield()
        await loading.value
        XCTAssertTrue(model.message.isMessageUnavailable)
    }

    // MARK: - Reload from the detail view

    func testReloadResultIsIgnoredOnceMessageIsUnavailable() {
        let unavailable: DataState<BaseMessage> = .failure(error: .messageUnavailable)
        XCTAssertFalse(unavailable.acceptsReloadResult)
    }

    func testReloadResultReplacesShownOrFailedMessage() {
        let shown: DataState<BaseMessage> = .done(response: Message(id: 51))
        let failed: DataState<BaseMessage> = .failure(error: UserFacingError(title: "offline"))
        XCTAssertTrue(shown.acceptsReloadResult)
        XCTAssertTrue(failed.acceptsReloadResult)
    }
}
