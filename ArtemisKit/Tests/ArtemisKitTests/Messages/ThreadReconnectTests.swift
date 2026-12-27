import APIClient
import Common
import Navigation
import SharedModels
import XCTest
@testable import Messages

/// Answers, edits and deletions sent while the websocket was down never arrive, so an open thread showed a stale
/// state until it was opened again. It now loads the message with its answers again after a reconnect.
@MainActor
final class ThreadReconnectTests: XCTestCase {

    private let path = ThreadPath(postId: 51,
                                  conversation: Conversation(conversation: Channel(id: 275))!,
                                  coursePath: CoursePath(id: 3))

    private func message(answerIds: [Int64]) -> Message {
        var message = Message(id: 51)
        message.answers = answerIds.map { AnswerMessage(id: $0) }
        return message
    }

    /// A model that loaded the message without answers and answers every later load with `reload`.
    private func viewModel(reloading reload: DataState<Message>) async -> (ThreadPathViewModel, MessageLoads) {
        let loads = MessageLoads(first: .done(response: message(answerIds: [])), later: reload)
        let model = ThreadPathViewModel(path: path, loader: { _, _, _ in await loads.next() }, subscribeToSocket: false)
        await model.loadMessage()
        return (model, loads)
    }

    private func send(_ events: [ArtemisStompConnectionEvent], to model: ThreadPathViewModel) async {
        let (stream, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)
        model.listen(toConnectionEvents: stream)
        events.forEach { continuation.yield($0) }
        continuation.finish()
        await model.reconnectTask?.value
    }

    private func answerIds(of model: ThreadPathViewModel) -> [Int64]? {
        (model.message.value as? Message)?.answers?.map(\.id)
    }

    func testReconnectReloadsTheMessageWithItsAnswers() async {
        let (model, loads) = await viewModel(reloading: .done(response: message(answerIds: [7])))

        await send([.disconnected, .connected], to: model)

        let count = await loads.count
        XCTAssertEqual(count, 2)
        XCTAssertEqual(answerIds(of: model), [7])
    }

    func testFirstConnectDoesNotReload() async {
        let (model, loads) = await viewModel(reloading: .done(response: message(answerIds: [7])))

        await send([.connected], to: model)

        let count = await loads.count
        XCTAssertEqual(count, 1)
        XCTAssertEqual(answerIds(of: model), [])
    }

    func testFailedReloadKeepsTheMessage() async {
        let (model, _) = await viewModel(reloading: .failure(error: UserFacingError(title: "Offline")))

        await send([.disconnected, .connected], to: model)

        XCTAssertEqual(answerIds(of: model), [])
    }

    func testMessageDeletedWhileOfflineBecomesUnavailable() async {
        let (model, _) = await viewModel(reloading: .failure(error: .messageUnavailable))

        await send([.disconnected, .connected], to: model)

        XCTAssertTrue(model.message.isMessageUnavailable)
    }

    // MARK: - Order of loads

    private func gatedModel() -> (ThreadPathViewModel, FirstRequestGate<DataState<Message>>) {
        let gate = FirstRequestGate<DataState<Message>>(next: .loading)
        let model = ThreadPathViewModel(path: path, loader: { _, _, _ in await gate.answer() }, subscribeToSocket: false)
        return (model, gate)
    }

    func testOlderLoadDoesNotOverwriteANewerOne() async {
        let (model, gate) = gatedModel()

        let first = Task { await model.loadMessage() }
        await gate.waitForRequest()
        await gate.answerNext(with: .done(response: message(answerIds: [8])))
        await model.loadMessage()
        await gate.release(with: .done(response: message(answerIds: [7])))
        await first.value

        XCTAssertEqual(answerIds(of: model), [8])
    }

    func testOlderLoadDoesNotOverwriteANewerReconnectReload() async {
        let (model, gate) = gatedModel()
        let (events, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)
        model.listen(toConnectionEvents: events)

        let first = Task { await model.loadMessage() }
        await gate.waitForRequest()
        await gate.answerNext(with: .done(response: message(answerIds: [8])))
        continuation.yield(.disconnected)
        continuation.yield(.connected)
        continuation.finish()
        await model.reconnectTask?.value
        await gate.release(with: .done(response: message(answerIds: [7])))
        await first.value

        XCTAssertEqual(answerIds(of: model), [8])
    }

    func testReloadThatFinishesAfterADeletionKeepsTheMessageUnavailable() async {
        let (model, gate) = gatedModel()
        model.message = .done(response: message(answerIds: []))
        let (events, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)
        model.listen(toConnectionEvents: events)

        continuation.yield(.disconnected)
        continuation.yield(.connected)
        await gate.waitForRequest()
        model.handle(MessageWebsocketDTO(post: message(answerIds: []), action: .delete, notification: nil))
        await gate.release(with: .done(response: message(answerIds: [7])))
        continuation.finish()
        await model.reconnectTask?.value

        XCTAssertTrue(model.message.isMessageUnavailable)
    }
}

/// Answers the first load of the message with `first` and every later one with `later`, and counts them.
private actor MessageLoads {
    private(set) var count = 0
    private let first: DataState<Message>
    private let later: DataState<Message>

    init(first: DataState<Message>, later: DataState<Message>) {
        self.first = first
        self.later = later
    }

    func next() -> DataState<Message> {
        count += 1
        return count == 1 ? first : later
    }
}
