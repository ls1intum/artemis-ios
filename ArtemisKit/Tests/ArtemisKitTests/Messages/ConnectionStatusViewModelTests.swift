import APIClient
import Common
import Observation
import SharedModels
import XCTest
@testable import Messages

/// Nothing showed that the websocket was down, so a list or a conversation that stopped updating looked current.
/// The bar must not flash for the short reconnects that happen whenever the app comes back to the foreground.
@MainActor
final class ConnectionStatusViewModelTests: XCTestCase {
    private var states: AsyncStream<ArtemisStompConnectionState>.Continuation!
    private var sleeper: ManualSleep!
    private var viewModel: ConnectionStatusViewModel!
    private var listening: Task<Void, Never>?

    override func setUp() async throws {
        try await super.setUp()
        let (stream, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionState.self)
        let sleeper = ManualSleep()
        states = continuation
        self.sleeper = sleeper
        viewModel = ConnectionStatusViewModel(connectionStates: { stream },
                                              sleep: { try await sleeper.sleep(for: $0) })
        listening = Task { [viewModel] in
            await viewModel?.listen()
        }
    }

    override func tearDown() async throws {
        listening?.cancel()
        listening = nil
        states = nil
        sleeper = nil
        viewModel = nil
        try await super.tearDown()
    }

    func testBarAppearsOnlyAfterTheConnectionWasMissingForTwoSeconds() async {
        states.yield(.connecting)
        await waitUntil("the delay starts") { [sleeper = sleeper!] in sleeper.requested.count == 1 }

        XCTAssertEqual(sleeper.requested, [.seconds(2)])
        XCTAssertFalse(viewModel.isConnecting, "The bar must wait for the delay")

        sleeper.elapse()
        await waitUntil("the bar appears") { [viewModel = viewModel!] in viewModel.isConnecting }
    }

    func testBarHidesWhenTheConnectionIsBack() async {
        states.yield(.disconnected)
        await waitUntil("the delay starts") { [sleeper = sleeper!] in sleeper.requested.count == 1 }
        sleeper.elapse()
        await waitUntil("the bar appears") { [viewModel = viewModel!] in viewModel.isConnecting }

        states.yield(.connected)

        await waitUntil("the bar hides") { [viewModel = viewModel!] in !viewModel.isConnecting }
    }

    func testShortDropShowsNoBar() async {
        states.yield(.disconnected)
        await waitUntil("the delay starts") { [sleeper = sleeper!] in sleeper.requested.count == 1 }

        states.yield(.connected)

        await waitUntil("the delay is cancelled") { [sleeper = sleeper!] in sleeper.cancelledCount == 1 }
        XCTAssertFalse(viewModel.isConnecting)
    }

    func testDelayThatEndsAsTheConnectionReturnsShowsNoBar() async throws {
        sleeper.ignoresCancellation = true
        states.yield(.disconnected)
        await waitUntil("the delay starts") { [sleeper = sleeper!] in sleeper.requested.count == 1 }
        let delay = try XCTUnwrap(viewModel.delayTask)

        states.yield(.connected)
        await waitUntil("the delay is cancelled") { [sleeper = sleeper!] in sleeper.cancelledCount == 1 }
        // The sleep had already ended when the cancel arrived, so it returns normally.
        sleeper.elapse()
        await delay.value

        XCTAssertFalse(viewModel.isConnecting, "The bar must not stay visible while connected")
    }

    func testChangeBetweenConnectingAndDisconnectedKeepsTheDelay() async {
        states.yield(.connecting)
        states.yield(.disconnected)
        states.yield(.connecting)
        await waitUntil("the delay starts") { [sleeper = sleeper!] in sleeper.requested.count == 1 }

        sleeper.elapse()

        await waitUntil("the bar appears") { [viewModel = viewModel!] in viewModel.isConnecting }
        XCTAssertEqual(sleeper.requested, [.seconds(2)], "One outage has one delay")
    }

    func testBarShowsAFailedReloadWhileConnected() {
        XCTAssertEqual(viewModel.status(for: nil), .hidden)
        XCTAssertEqual(viewModel.status(for: .upToDate), .hidden)
        XCTAssertEqual(viewModel.status(for: .outdated), .outdated)
        XCTAssertEqual(viewModel.status(for: .updating), .updating)
    }

    func testMissingConnectionComesBeforeAFailedReload() async {
        states.yield(.disconnected)
        await waitUntil("the delay starts") { [sleeper = sleeper!] in sleeper.requested.count == 1 }
        sleeper.elapse()
        await waitUntil("the bar appears") { [viewModel = viewModel!] in viewModel.isConnecting }

        XCTAssertEqual(viewModel.status(for: .outdated), .connecting)
        XCTAssertEqual(viewModel.status(for: .updating), .connecting)
    }

    func testBarFollowsTheFailedReloadAndRetryOfAConversation() async throws {
        let conversation = try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: ReconcileMessagesService(pages: { _ in .failure(error: UserFacingError(title: "offline")) },
                                                      forwarded: .done(response: [])),
            skipLoadingData: true)
        conversation.requestReconcile()
        await conversation.reconcileTask?.value

        // The conversation and a thread opened from it share this view model and pass its status to their bars.
        XCTAssertEqual(viewModel.status(for: conversation.dataStatus), .outdated)

        conversation.retryReconcile()
        XCTAssertEqual(viewModel.status(for: conversation.dataStatus), .updating)
        await conversation.reconcileTask?.value
        XCTAssertEqual(viewModel.status(for: conversation.dataStatus), .outdated)
    }
}

/// A sleep that ends when the test says so, or when its task is cancelled.
@MainActor
@Observable
private final class ManualSleep {
    private(set) var requested: [Duration] = []
    private(set) var cancelledCount = 0
    /// Makes the sleep return normally after a cancel, like a sleep that ended just before it.
    @ObservationIgnored var ignoresCancellation = false
    @ObservationIgnored private var pending: [AsyncStream<Void>.Continuation] = []
    @ObservationIgnored private var held: [CheckedContinuation<Void, Never>] = []

    func sleep(for duration: Duration) async throws {
        if ignoresCancellation {
            requested.append(duration)
            await withTaskCancellationHandler {
                await withCheckedContinuation { held.append($0) }
            } onCancel: {
                Task { @MainActor in
                    self.cancelledCount += 1
                }
            }
            return
        }
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        pending.append(continuation)
        requested.append(duration)
        // The iteration ends at once when the task is cancelled.
        for await _ in stream {
            break
        }
        if Task.isCancelled {
            cancelledCount += 1
            throw CancellationError()
        }
    }

    func elapse() {
        pending.forEach { $0.finish() }
        pending = []
        held.forEach { $0.resume() }
        held = []
    }
}
