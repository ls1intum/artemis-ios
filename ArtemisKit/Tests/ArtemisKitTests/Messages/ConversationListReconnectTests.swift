import APIClient
import Common
import SharedModels
import XCTest
@testable import Messages

/// Messages and membership changes sent while the websocket was down never arrive, so the conversation list showed
/// stale unread counts and conversations until the user pulled to refresh. It now loads the conversations again after
/// a reconnect and when the app returns to the foreground, keeping the visible list while it loads.
@MainActor
final class ConversationListReconnectTests: XCTestCase {

    private func channel(id: Int64, unread: Int) -> Conversation {
        var channel = Channel.mock
        channel.id = id
        channel.unreadMessagesCount = unread
        return .channel(conversation: channel)
    }

    private func unreadCounts(of model: MessagesAvailableViewModel) -> [Int?] {
        model.allConversations.value?.map { $0.baseConversation.unreadMessagesCount } ?? []
    }

    private func makeModel(answering result: DataState<[Conversation]>) -> (MessagesAvailableViewModel, LoadCounter) {
        let counter = LoadCounter()
        let service = ReconcileMessagesService(pages: { _ in .loading }, forwarded: .loading) {
            await counter.record()
            return result
        }
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: service)
        model.allConversations = .done(response: [channel(id: 1, unread: 0)])
        return (model, counter)
    }

    private func send(_ events: [ArtemisStompConnectionEvent], to model: MessagesAvailableViewModel) async {
        let (stream, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)
        model.listen(toConnectionEvents: stream)
        events.forEach { continuation.yield($0) }
        continuation.finish()
        await model.reconnectTask?.value
    }

    func testReconnectReloadsTheConversationsOnce() async {
        let (model, counter) = makeModel(answering: .done(response: [channel(id: 1, unread: 2)]))

        await send([.disconnected, .connected, .connected], to: model)

        let loads = await counter.count
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(unreadCounts(of: model), [2])
        XCTAssertFalse(model.isLoading)
    }

    func testFirstConnectDoesNotReload() async {
        let (model, counter) = makeModel(answering: .done(response: [channel(id: 1, unread: 2)]))

        await send([.connected], to: model)

        let loads = await counter.count
        XCTAssertEqual(loads, 0)
        XCTAssertEqual(unreadCounts(of: model), [0])
    }

    func testFailedReloadKeepsTheConversationsAndShowsNoError() async {
        let (model, counter) = makeModel(answering: .failure(error: UserFacingError(title: "Offline")))

        await send([.disconnected, .connected], to: model)

        let loads = await counter.count
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(unreadCounts(of: model), [0])
        XCTAssertFalse(model.showError)
    }

    func testForegroundRefreshReloadsTheConversations() async {
        let (model, counter) = makeModel(answering: .done(response: [channel(id: 1, unread: 2)]))

        await model.refreshConversationsSilently()

        let loads = await counter.count
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(unreadCounts(of: model), [2])
    }

    func testForegroundRefreshWaitsForTheInitialLoad() async {
        let (model, counter) = makeModel(answering: .done(response: [channel(id: 1, unread: 2)]))
        model.allConversations = .loading

        await model.refreshConversationsSilently()

        let loads = await counter.count
        XCTAssertEqual(loads, 0)
        XCTAssertNil(model.allConversations.value)
    }

    private func gatedModel() -> (MessagesAvailableViewModel, FirstRequestGate<DataState<[Conversation]>>) {
        let gate = FirstRequestGate<DataState<[Conversation]>>(next: .loading)
        let service = ReconcileMessagesService(pages: { _ in .loading }, forwarded: .loading) {
            await gate.answer()
        }
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: service)
        model.allConversations = .done(response: [channel(id: 1, unread: 0)])
        return (model, gate)
    }

    func testSilentRefreshDoesNotOverwriteANewerLoad() async {
        let (model, gate) = gatedModel()

        let refresh = Task { await model.refreshConversationsSilently() }
        await gate.waitForRequest()
        // A load the user started later answers first, and its newer state must stay.
        await gate.answerNext(with: .done(response: [channel(id: 1, unread: 3)]))
        await model.loadConversations()
        await gate.release(with: .done(response: [channel(id: 1, unread: 2)]))
        await refresh.value

        XCTAssertEqual(unreadCounts(of: model), [3])
    }

    func testLoadDoesNotOverwriteANewerSilentRefresh() async {
        let (model, gate) = gatedModel()

        let load = Task { await model.loadConversations() }
        await gate.waitForRequest()
        // A refresh after a reconnect answers first, and its newer state must stay.
        await gate.answerNext(with: .done(response: [channel(id: 1, unread: 3)]))
        await model.refreshConversationsSilently()
        await gate.release(with: .done(response: [channel(id: 1, unread: 2)]))
        await load.value

        XCTAssertEqual(unreadCounts(of: model), [3])
    }
}

/// Counts the requests for the conversations.
private actor LoadCounter {
    private(set) var count = 0

    func record() {
        count += 1
    }
}
