import APIClient
import Common
import Foundation
import SharedModels
import XCTest
@testable import Messages

/// A conversation whose reload after a reconnect failed may miss deletions and edits, so it must show that it is
/// outdated and offer a retry. Reloads after reconnects and retries must never overlap, and the status must follow the
/// last one.
@MainActor
final class ConversationDataStatusTests: XCTestCase {
    private func viewModel(
        loadForwarded: (@Sendable () async -> DataState<[ForwardedMessagesGroupDTO]>)? = nil,
        pages: @escaping @Sendable (Int) async -> DataState<[Message]>
    ) throws -> ConversationViewModel {
        var service = ReconcileMessagesService(pages: pages, forwarded: .done(response: []))
        service.loadForwarded = loadForwarded
        return try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: service,
            skipLoadingData: true)
    }

    private func message(id: Int64) -> Message {
        var message = Message(id: id)
        message.content = "message"
        message.conversation = MessagesServiceStub.conversation
        return message
    }

    private func ids(of model: ConversationViewModel) -> Set<Int64> {
        Set(model.messages.map(\.id))
    }

    /// Runs a reconcile that fails, so the messages are outdated.
    private func makeOutdated(_ model: ConversationViewModel) async {
        model.requestReconcile()
        await model.reconcileTask?.value
        XCTAssertEqual(model.dataStatus, .outdated)
    }

    func testFailedReloadAfterReconnectMarksTheMessagesOutdated() async throws {
        let model = try viewModel { _ in offlinePage() }
        model.messages = [.message(message(id: 1))]
        let (events, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)

        model.listen(toConnectionEvents: events)
        continuation.yield(.connected)
        continuation.finish()
        await model.reconnectTask?.value
        await model.reconcileTask?.value

        XCTAssertEqual(model.dataStatus, .outdated)
        XCTAssertEqual(ids(of: model), [1], "The loaded messages stay")
    }

    func testSuccessfulRetryShowsTheCurrentMessages() async throws {
        let counter = RequestCounter()
        let current = [message(id: 2)]
        let model = try viewModel { _ in
            await counter.next() == 0 ? offlinePage() : .done(response: current)
        }
        model.messages = [.message(message(id: 1))]
        await makeOutdated(model)

        model.retryReconcile()
        XCTAssertEqual(model.dataStatus, .updating)
        await model.reconcileTask?.value

        XCTAssertEqual(model.dataStatus, .upToDate)
        XCTAssertEqual(ids(of: model), [2])
    }

    func testRetryThatFailsAgainKeepsTheRetry() async throws {
        let model = try viewModel { _ in offlinePage() }
        await makeOutdated(model)

        model.retryReconcile()
        await model.reconcileTask?.value

        XCTAssertEqual(model.dataStatus, .outdated)
    }

    func testRetryWhileUpdatingStartsNoSecondReload() async throws {
        let counter = RequestCounter()
        let gate = ResponseGate()
        let (model, started) = try await outdatedViewModel(counter: counter, inFlight: InFlightRecorder(), gates: [gate])
        var startedRequests = started.makeAsyncIterator()

        model.retryReconcile()
        _ = await startedRequests.next()
        model.retryReconcile()
        await gate.open(with: .done(response: [message(id: 1)]))
        await model.reconcileTask?.value

        let requests = await counter.count
        XCTAssertEqual(requests, 2, "One failed reload and one retry")
        XCTAssertEqual(model.dataStatus, .upToDate)
    }

    func testNextReconnectClearsTheOutdatedState() async throws {
        let counter = RequestCounter()
        let model = try viewModel { _ in
            await counter.next() == 0 ? offlinePage() : .done(response: [])
        }
        let (events, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)
        model.listen(toConnectionEvents: events)

        continuation.yield(.connected)
        await waitUntil("the reload fails") { [model] in model.dataStatus == .outdated }
        continuation.yield(.connected)

        await waitUntil("the next reload succeeds") { [model] in model.dataStatus == .upToDate }
        continuation.finish()
        await model.reconnectTask?.value
    }

    /// A view model whose first reload failed. Its next page requests wait for `gates` in order and report their
    /// index when they wait. Requests beyond the gates fail at once, so an unexpected request shows in the count
    /// instead of hanging the test.
    private func outdatedViewModel(
        counter: RequestCounter,
        inFlight: InFlightRecorder,
        gates: [ResponseGate]
    ) async throws -> (ConversationViewModel, AsyncStream<Int>) {
        let (started, startedContinuation) = AsyncStream.makeStream(of: Int.self)
        let model = try viewModel { _ in
            let index = await counter.next()
            guard index > 0 else {
                return offlinePage()
            }
            guard index <= gates.count else {
                return offlinePage()
            }
            await inFlight.begin()
            let response = await gates[index - 1].wait(signalling: startedContinuation, index: index)
            await inFlight.end()
            return response
        }
        await makeOutdated(model)
        return (model, started)
    }

    func testRetryDuringAReloadAfterReconnectWaitsForIt() async throws {
        let counter = RequestCounter()
        let inFlight = InFlightRecorder()
        let first = ResponseGate()
        let second = ResponseGate()
        let (model, started) = try await outdatedViewModel(counter: counter, inFlight: inFlight, gates: [first, second])
        var startedRequests = started.makeAsyncIterator()

        // The websocket reconnects, and the user taps retry while that reload runs.
        model.requestReconcile()
        _ = await startedRequests.next()
        model.retryReconcile()
        await first.open(with: offlinePage())
        _ = await startedRequests.next()

        XCTAssertEqual(model.dataStatus, .updating, "The earlier reload must not end the retry")
        await second.open(with: .done(response: [message(id: 1)]))
        await model.reconcileTask?.value

        XCTAssertEqual(model.dataStatus, .upToDate)
        let requests = await counter.count
        let maximum = await inFlight.maximum
        XCTAssertEqual(requests, 3)
        XCTAssertEqual(maximum, 1, "Reloads never overlap")
    }

    func testReconnectDuringARetryReloadsOnceMore() async throws {
        let counter = RequestCounter()
        let inFlight = InFlightRecorder()
        let first = ResponseGate()
        let second = ResponseGate()
        let (model, started) = try await outdatedViewModel(counter: counter, inFlight: inFlight, gates: [first, second])
        var startedRequests = started.makeAsyncIterator()

        model.retryReconcile()
        _ = await startedRequests.next()
        model.requestReconcile()
        model.requestReconcile()
        await first.open(with: .done(response: []))
        _ = await startedRequests.next()

        XCTAssertEqual(model.dataStatus, .updating, "The status follows the last reload")
        await second.open(with: offlinePage())
        await model.reconcileTask?.value

        XCTAssertEqual(model.dataStatus, .outdated)
        let requests = await counter.count
        let maximum = await inFlight.maximum
        XCTAssertEqual(requests, 3, "Two requests during a run cause one more run")
        XCTAssertEqual(maximum, 1, "Reloads never overlap")
    }

    func testWebsocketMessagesDuringConsecutiveReloadsAreKept() async throws {
        let counter = RequestCounter()
        let first = ResponseGate()
        let second = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Int.self)
        let model = try viewModel { _ in
            let index = await counter.next()
            return await (index == 0 ? first : second).wait(signalling: startedContinuation, index: index)
        }
        let (socket, socketContinuation) = AsyncStream.makeStream(of: MessageWebsocketDTO.self)
        model.listen(to: socket)
        var startedRequests = started.makeAsyncIterator()

        model.requestReconcile()
        _ = await startedRequests.next()
        model.requestReconcile()
        socketContinuation.yield(MessageWebsocketDTO(post: message(id: 5), action: .create, notification: nil))
        await waitUntil("the first message arrives") { [model] in model.messages.contains(.of(id: 5)) }
        await first.open(with: .done(response: [message(id: 1)]))
        _ = await startedRequests.next()
        XCTAssertEqual(ids(of: model), [1, 5], "The first reload keeps the message that arrived while it ran")
        socketContinuation.yield(MessageWebsocketDTO(post: message(id: 6), action: .create, notification: nil))
        await waitUntil("the second message arrives") { [model] in model.messages.contains(.of(id: 6)) }
        await second.open(with: .done(response: [message(id: 1), message(id: 5)]))
        await model.reconcileTask?.value
        socketContinuation.finish()

        XCTAssertEqual(ids(of: model), [1, 5, 6])
        XCTAssertEqual(model.dataStatus, .upToDate)
    }

    func testFilterChangeDuringARetryEndsUpToDateWhenTheRetryFinishesFirst() async throws {
        try await filterChangeDuringARetry(retryFinishesFirst: true)
    }

    func testFilterChangeDuringARetryEndsUpToDateWhenTheFilterLoadFinishesFirst() async throws {
        try await filterChangeDuringARetry(retryFinishesFirst: false)
    }

    private func filterChangeDuringARetry(retryFinishesFirst: Bool) async throws {
        let counter = RequestCounter()
        let retry = ResponseGate()
        let filterLoad = ResponseGate()
        let (started, startedContinuation) = AsyncStream.makeStream(of: Int.self)
        let model = try viewModel { _ in
            let index = await counter.next()
            guard index > 0 else {
                return offlinePage()
            }
            return await (index == 1 ? retry : filterLoad).wait(signalling: startedContinuation, index: index)
        }
        await makeOutdated(model)
        model.isLoadingMessages = false
        var startedRequests = started.makeAsyncIterator()

        model.retryReconcile()
        _ = await startedRequests.next()
        model.filter = MessageRequestFilter()
        _ = await startedRequests.next()
        if retryFinishesFirst {
            await retry.open(with: .done(response: [message(id: 1)]))
            await model.reconcileTask?.value
            await filterLoad.open(with: .done(response: [message(id: 2)]))
            await waitUntil("the filter load finishes") { [model] in !model.isLoadingMessages }
        } else {
            await filterLoad.open(with: .done(response: [message(id: 2)]))
            await waitUntil("the filter load finishes") { [model] in !model.isLoadingMessages }
            await retry.open(with: .done(response: [message(id: 1)]))
            await model.reconcileTask?.value
        }

        XCTAssertEqual(ids(of: model), [2], "The filter's messages replace the older reload")
        XCTAssertEqual(model.dataStatus, .upToDate)
    }

    func testFilterChangeWhilePreviewsLoadDoesNotReportTheRetryAsSuccessful() async throws {
        let counter = RequestCounter()
        let previews = PreviewGate()
        let (previewsStarted, previewsStartedContinuation) = AsyncStream.makeStream(of: Void.self)
        let forwarding = {
            var forwarding = message(id: 1)
            forwarding.hasForwardedMessages = true
            return forwarding
        }()
        let model = try viewModel(loadForwarded: {
            await previews.wait(signalling: previewsStartedContinuation)
        }, pages: { _ in
            // The reload after the reconnect fails, the retry succeeds, and the load of the new filter fails.
            await counter.next() == 1 ? .done(response: [forwarding]) : offlinePage()
        })
        await makeOutdated(model)
        model.isLoadingMessages = false

        model.retryReconcile()
        for await _ in previewsStarted.prefix(1) {}
        model.filter = MessageRequestFilter()
        await waitUntil("the filter load fails") { [model] in !model.isLoadingMessages }
        await previews.open()
        await model.reconcileTask?.value

        XCTAssertEqual(model.dataStatus, .outdated)
    }

    func testCancelledReloadPublishesNothing() async throws {
        let (model, _) = try await cancelledRetry(requestingAnother: false)
        XCTAssertEqual(ids(of: model), [1], "A cancelled reload must not replace the messages")
        XCTAssertEqual(model.dataStatus, .updating, "A cancelled reload must not report its result")
    }

    func testCancelledReloadStartsNoFollowingReload() async throws {
        let (_, counter) = try await cancelledRetry(requestingAnother: true)
        let requests = await counter.count
        XCTAssertEqual(requests, 2, "No reload follows a cancel")
    }

    /// Starts a retry, cancels it while its request waits, and then lets the request succeed.
    private func cancelledRetry(requestingAnother: Bool) async throws -> (ConversationViewModel, RequestCounter) {
        let counter = RequestCounter()
        let gate = ResponseGate()
        let (model, started) = try await outdatedViewModel(counter: counter, inFlight: InFlightRecorder(), gates: [gate])
        model.messages = [.message(message(id: 1))]
        var startedRequests = started.makeAsyncIterator()
        model.retryReconcile()
        _ = await startedRequests.next()
        if requestingAnother {
            model.requestReconcile()
        }
        let task = try XCTUnwrap(model.reconcileTask)
        task.cancel()
        await gate.open(with: .done(response: [message(id: 2)]))
        await task.value
        return (model, counter)
    }
}

/// The response of a page request while the device is offline.
private func offlinePage() -> DataState<[Message]> {
    .failure(error: UserFacingError(title: "offline"))
}

/// Numbers the requests in the order they arrive.
private actor RequestCounter {
    private(set) var count = 0

    func next() -> Int {
        defer {
            count += 1
        }
        return count
    }
}

/// Records the most requests that were in flight at once.
private actor InFlightRecorder {
    private var current = 0
    private(set) var maximum = 0

    func begin() {
        current += 1
        maximum = max(maximum, current)
    }

    func end() {
        current -= 1
    }
}

/// Holds a page response back until the test releases it.
private actor ResponseGate {
    private var continuation: CheckedContinuation<DataState<[Message]>, Never>?

    /// Signals `started` with the request's `index` once the request is waiting, so `open(with:)` cannot run before it.
    func wait(signalling started: AsyncStream<Int>.Continuation, index: Int) async -> DataState<[Message]> {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            started.yield(index)
        }
    }

    func open(with response: DataState<[Message]>) {
        continuation?.resume(returning: response)
        continuation = nil
    }
}

/// Holds the forwarded previews back until the test releases them.
private actor PreviewGate {
    private var continuation: CheckedContinuation<DataState<[ForwardedMessagesGroupDTO]>, Never>?

    func wait(signalling started: AsyncStream<Void>.Continuation) async -> DataState<[ForwardedMessagesGroupDTO]> {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            started.yield()
        }
    }

    func open() {
        continuation?.resume(returning: .done(response: []))
        continuation = nil
    }
}
