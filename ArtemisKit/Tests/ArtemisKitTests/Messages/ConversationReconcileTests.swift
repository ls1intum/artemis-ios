import APIClient
import Common
import Observation
import SharedModels
import XCTest
@testable import Messages

/// After the websocket reconnects, the loaded messages are replaced with the server's current state.
@MainActor
final class ConversationReconcileTests: XCTestCase {
    private let pageSize = MessagesServiceImpl.GetMessagesRequest.size

    private func viewModel(
        forwarded: DataState<[ForwardedMessagesGroupDTO]> = .loading,
        pages: @escaping @Sendable (Int) async -> DataState<[Message]>
    ) throws -> ConversationViewModel {
        try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: ReconcileMessagesService(pages: pages, forwarded: forwarded),
            skipLoadingData: true)
    }

    private func message(id: Int64, content: String = "message") -> Message {
        var message = Message(id: id)
        message.content = content
        message.conversation = MessagesServiceStub.conversation
        return message
    }

    private func messages(ids: ClosedRange<Int64>) -> [Message] {
        ids.map { message(id: $0) }
    }

    private func deliver(_ dto: MessageWebsocketDTO, to model: ConversationViewModel) async {
        let (stream, continuation) = AsyncStream.makeStream(of: MessageWebsocketDTO.self)
        model.listen(to: stream)
        continuation.yield(dto)
        continuation.finish()
        await model.socketTask?.value
    }

    private func ids(of model: ConversationViewModel) -> Set<Int64> {
        Set(model.messages.map(\.id))
    }

    func testReconcileRemovesMessageDeletedWhileOffline() async throws {
        let current = [message(id: 1), message(id: 2)]
        let model = try viewModel { _ in .done(response: current) }
        model.messages = [.message(message(id: 1)), .message(message(id: 2)), .message(message(id: 3))]

        await model.reconcileLoadedMessages()

        XCTAssertEqual(ids(of: model), [1, 2])
    }

    func testReconcileShowsMessagesCreatedAndEditedWhileOffline() async throws {
        let current = [message(id: 1, content: "edited"), message(id: 2)]
        let model = try viewModel { _ in .done(response: current) }
        model.messages = [.message(message(id: 1, content: "original"))]

        await model.reconcileLoadedMessages()

        XCTAssertEqual(ids(of: model), [1, 2])
        XCTAssertEqual(model.messages.first { $0.id == 1 }?.rawValue.content, "edited")
    }

    func testReconcileNotifiesObserversOfAnEditWithUnchangedIds() async throws {
        let current = [message(id: 1, content: "edited")]
        let model = try viewModel { _ in .done(response: current) }
        model.messages = [.message(message(id: 1, content: "original"))]
        let changed = ChangeFlag()
        withObservationTracking {
            _ = model.messages
        } onChange: {
            changed.set()
        }

        await model.reconcileLoadedMessages()

        XCTAssertTrue(changed.value)
        XCTAssertEqual(model.messages.first?.rawValue.content, "edited")
    }

    func testRepeatedReconcilesKeepAShortLastPageThatWasLoaded() async throws {
        let recorder = PageRecorder()
        let full = messages(ids: 1...Int64(pageSize))
        let older = [message(id: 1000), message(id: 1001)]
        let model = try viewModel { page in
            await recorder.record(page)
            return .done(response: page == 0 ? full : older)
        }
        await model.loadMessages()
        await model.loadEarlierMessages()
        XCTAssertEqual(model.messages.count, pageSize + 2)

        await model.reconcileLoadedMessages()
        await model.reconcileLoadedMessages()

        let requested = await recorder.pages
        XCTAssertEqual(requested, [0, 1, 0, 1, 0, 1])
        XCTAssertEqual(ids(of: model), Set((full + older).map(\.id)))
    }

    func testLoadStartedBeforeTheReconcileDoesNotUndoIt() async throws {
        let gate = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let counter = RequestCounter()
        let current = [message(id: 1)]
        let model = try viewModel { _ in
            guard await counter.next() == 0 else {
                return .done(response: current)
            }
            return await gate.wait(signalling: startedContinuation)
        }

        let load = Task { await model.loadMessages() }
        for await _ in started.prefix(1) {}
        await model.reconcileLoadedMessages()
        await gate.open(with: .done(response: [message(id: 1), message(id: 2)]))
        await load.value

        XCTAssertEqual(ids(of: model), [1])
    }

    func testLoadStartedDuringTheReconcileDoesNotUndoIt() async throws {
        let reconcileGate = ResponseGate()
        let loadGate = ResponseGate()
        let (reconcileStarted, reconcileStartedContinuation) = AsyncStream.makeStream(of: Void.self)
        let (loadStarted, loadStartedContinuation) = AsyncStream.makeStream(of: Void.self)
        let counter = RequestCounter()
        let model = try viewModel { _ in
            guard await counter.next() == 0 else {
                return await loadGate.wait(signalling: loadStartedContinuation)
            }
            return await reconcileGate.wait(signalling: reconcileStartedContinuation)
        }
        model.messages = [.message(message(id: 1)), .message(message(id: 2))]

        let reconcile = Task { await model.reconcileLoadedMessages() }
        for await _ in reconcileStarted.prefix(1) {}
        let load = Task { await model.loadMessages() }
        for await _ in loadStarted.prefix(1) {}
        await reconcileGate.open(with: .done(response: [message(id: 1)]))
        _ = await reconcile.value
        await loadGate.open(with: .done(response: [message(id: 1), message(id: 2)]))
        await load.value

        XCTAssertEqual(ids(of: model), [1])
    }

    func testEarlierPageDroppedByAFailedReconcileIsRequestedAgain() async throws {
        let recorder = PageRecorder()
        let gate = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let counter = RequestCounter()
        let model = try viewModel { page in
            await recorder.record(page)
            switch await counter.next() {
            case 0:
                return await gate.wait(signalling: startedContinuation)
            case 1:
                return .failure(error: UserFacingError(title: "offline"))
            default:
                return .done(response: [])
            }
        }
        model.messages = [.message(message(id: 1))]

        let load = Task { await model.loadEarlierMessages() }
        for await _ in started.prefix(1) {}
        await model.reconcileLoadedMessages()
        await gate.open(with: .done(response: [message(id: 2)]))
        await load.value
        await model.loadEarlierMessages()

        let requested = await recorder.pages
        XCTAssertEqual(requested, [1, 0, 1])
    }

    func testFailedForwardedMessagesAfterReconcileShowNoError() async throws {
        var forwarding = message(id: 1, content: "edited")
        forwarding.hasForwardedMessages = true
        let gate = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let model = try viewModel(forwarded: .failure(error: UserFacingError(title: "offline"))) { _ in
            await gate.wait(signalling: startedContinuation)
        }
        model.messages = [.message(message(id: 1)), .message(message(id: 2))]
        let errorShown = expectation(description: "error shown")
        errorShown.isInverted = true
        withObservationTracking {
            _ = model.showError
        } onChange: {
            errorShown.fulfill()
        }

        let reconcile = Task { await model.reconcileLoadedMessages() }
        for await _ in started.prefix(1) {}
        await deliver(.init(post: message(id: 3), action: .create, notification: nil), to: model)
        await gate.open(with: .done(response: [forwarding]))
        _ = await reconcile.value
        // A replayed message must not load the forwarded previews with an error alert of its own.
        await fulfillment(of: [errorShown], timeout: 1)

        XCTAssertEqual(ids(of: model), [1, 3])
        XCTAssertEqual(model.messages.first { $0.id == 1 }?.rawValue.content, "edited")
        XCTAssertFalse(model.showError)
    }

    func testFailedReconcileKeepsTheLoadedMessagesWithoutAnError() async throws {
        let model = try viewModel { _ in .failure(error: UserFacingError(title: "offline")) }
        model.messages = [.message(message(id: 1)), .message(message(id: 2))]

        await model.reconcileLoadedMessages()

        XCTAssertEqual(ids(of: model), [1, 2])
        XCTAssertFalse(model.showError)
    }

    func testDeleteArrivingDuringReconcileIsNotUndone() async throws {
        let gate = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let model = try viewModel { _ in await gate.wait(signalling: startedContinuation) }
        model.messages = [.message(message(id: 1)), .message(message(id: 2))]

        let reconcile = Task { await model.reconcileLoadedMessages() }
        for await _ in started.prefix(1) {}
        await deliver(.init(post: message(id: 2), action: .delete, notification: nil), to: model)
        await gate.open(with: .done(response: [message(id: 1), message(id: 2)]))
        _ = await reconcile.value

        XCTAssertEqual(ids(of: model), [1])
    }

    func testMessageArrivingDuringReconcileIsKept() async throws {
        let gate = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let model = try viewModel { _ in await gate.wait(signalling: startedContinuation) }
        model.messages = [.message(message(id: 1))]

        let reconcile = Task { await model.reconcileLoadedMessages() }
        for await _ in started.prefix(1) {}
        await deliver(.init(post: message(id: 3), action: .create, notification: nil), to: model)
        await gate.open(with: .done(response: [message(id: 1)]))
        _ = await reconcile.value

        XCTAssertEqual(ids(of: model), [1, 3])
    }

    func testFilterChangeDuringReconcileDiscardsItsResponse() async throws {
        let gate = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let model = try viewModel { _ in await gate.wait(signalling: startedContinuation) }
        model.messages = [.message(message(id: 1)), .message(message(id: 2))]

        let reconcile = Task { await model.reconcileLoadedMessages() }
        for await _ in started.prefix(1) {}
        model.filter.selectedFilter = try XCTUnwrap(model.filter.filters.first?.name)
        await gate.open(with: .done(response: [message(id: 1)]))
        _ = await reconcile.value

        XCTAssertEqual(ids(of: model), [1, 2])
    }

    func testLoadingEarlierMessagesWaitsForTheReconcile() async throws {
        let recorder = PageRecorder()
        let gate = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let model = try viewModel { page in
            await recorder.record(page)
            guard page == 0 else {
                return .done(response: [])
            }
            return await gate.wait(signalling: startedContinuation)
        }
        model.messages = [.message(message(id: 1))]

        let reconcile = Task { await model.reconcileLoadedMessages() }
        for await _ in started.prefix(1) {}
        await model.loadEarlierMessages()
        await gate.open(with: .done(response: [message(id: 1)]))
        _ = await reconcile.value

        let requested = await recorder.pages
        XCTAssertEqual(requested, [0])
    }

    func testConnectedEventReconciles() async throws {
        let current = [message(id: 1)]
        let model = try viewModel { _ in .done(response: current) }
        model.messages = [.message(message(id: 1)), .message(message(id: 2))]
        let (events, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)

        model.listen(toConnectionEvents: events)
        continuation.yield(.connected)
        continuation.finish()
        await model.reconnectTask?.value
        // The listener only requests the reconcile, which runs in a task of its own.
        await model.reconcileTask?.value

        XCTAssertEqual(ids(of: model), [1])
    }

    func testDisconnectedEventDoesNotReconcile() async throws {
        let recorder = PageRecorder()
        let model = try viewModel { page in
            await recorder.record(page)
            return .done(response: [])
        }
        let (events, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)

        model.listen(toConnectionEvents: events)
        continuation.yield(.disconnected)
        continuation.finish()
        await model.reconnectTask?.value

        let requested = await recorder.pages
        XCTAssertEqual(requested, [])
    }
}

/// Records whether an observed property changed.
private final class ChangeFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var changed = false

    var value: Bool {
        lock.withLock { changed }
    }

    func set() {
        lock.withLock { changed = true }
    }
}

/// Numbers the requests in the order they arrive.
private actor RequestCounter {
    private var count = 0

    func next() -> Int {
        defer {
            count += 1
        }
        return count
    }
}

/// Records the requested pages.
private actor PageRecorder {
    private(set) var pages: [Int] = []

    func record(_ page: Int) {
        pages.append(page)
    }
}

/// Holds a response back until the test releases it.
private actor ResponseGate {
    private var continuation: CheckedContinuation<DataState<[Message]>, Never>?

    /// Signals `started` once the request is waiting, so `open(with:)` cannot run before it.
    func wait(signalling started: AsyncStream<Void>.Continuation) async -> DataState<[Message]> {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            started.yield()
        }
    }

    func open(with response: DataState<[Message]>) {
        continuation?.resume(returning: response)
        continuation = nil
    }
}
