import Common
import SharedModels
import SwiftData
import XCTest
@testable import Messages

/// The sender under test with fake attempts, notifications and session, a fixed clock and waits that the test ends.
@MainActor
final class QueuedMessageSenderFixture {
    let host = "artemis.example"
    let courseId = 3
    let conversationId = 7

    let repository: MessagesRepository
    let transport = QueuedMessageTransportFake()
    let notifier = QueuedMessageNotifierFake()
    let session = LoginSessionStub()
    var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let waits = TestGate()
    /// The waits for a next attempt that the sender asked for.
    let waitDurations = Locked<[Duration]>([])
    var conversations: DataState<[Conversation]> = .done(response: [])
    /// Replaces the answer of the conversation list, for example with one that waits until it is cancelled.
    var loadConversations: (@MainActor () async -> DataState<[Conversation]>)?
    private(set) var loads = 0
    /// `false` while the server of the session is unknown, so the queue cannot be read.
    var isServerAvailable = true
    /// Makes every save of the queue fail, as a full disk would, and rolls the change back like the repository.
    var failsSaving = false

    init() throws {
        repository = try MessagesRepository(inMemory: true)
    }

    /// Waits until `condition` holds; the fakes are not observable, so it is checked every few milliseconds.
    func poll(_ description: String, _ condition: () throws -> Bool) async throws {
        for _ in 0..<200 {
            if try condition() {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting until \(description)")
    }

    func makeService() -> QueuedMessageServiceImpl {
        QueuedMessageServiceImpl(
            repository: repository,
            transport: transport,
            notifier: notifier,
            loginSession: session,
            host: { [weak self, host] in self?.isServerAvailable == true ? host : nil },
            loadConversations: { [weak self] _ in
                guard let self else {
                    return .loading
                }
                loads += 1
                return await loadConversations?() ?? conversations
            },
            now: { [weak self, clock] in self?.clock ?? clock },
            sleep: { [waits, waitDurations] duration in
                waitDurations.value.append(duration)
                await waits.wait()
            },
            saveQueueChange: { [weak self] in
                guard let self, failsSaving else {
                    try self?.repository.saveQueueChange()
                    return
                }
                repository.container.mainContext.rollback()
                throw CocoaError(.fileWriteOutOfSpace)
            })
    }

    /// Queues a message whose stored request is its text, so a test reads the text from the attempt; `hasRequest` is
    /// `false` for a message of the old schema.
    @discardableResult
    func queueMessage(_ text: String, secondsAgo: TimeInterval = 0, hasRequest: Bool = true) throws -> ConversationOfflineMessageModel {
        try repository.insertConversationOfflineMessage(host: host, courseId: courseId, conversationId: conversationId,
                                                        date: clock.addingTimeInterval(-secondsAgo), text: text,
                                                        requestData: hasRequest ? Data(text.utf8) : nil)
    }

    func queueReply(_ text: String, to postId: Int) throws {
        try repository.insertMessageOfflineAnswer(host: host, courseId: courseId, conversationId: conversationId, messageId: postId,
                                                  date: clock, text: text, requestData: Data(text.utf8))
    }

    func sentTexts() -> [String] {
        transport.sends.map(\.text)
    }

    /// Ends the attempt `index` and waits until `service` has handled its end.
    func finish(_ index: Int, of service: QueuedMessageServiceImpl, with result: QueuedMessageSendResult = .sent, message: Message? = nil) async throws {
        let send = try XCTUnwrap(transport.sends.indices.contains(index) ? transport.sends[index] : nil)
        let clientID = try XCTUnwrap(repository.fetchQueuedMessages(host: host).first { $0.requestData == send.body }?.clientID)
        let handling = service.runningAttempts[clientID]?.handling
        transport.end(send, with: QueuedMessageAttempt(result: result, message: message))
        await handling?.value
    }
}

/// Holds waiting work, such as the wait for the next attempt, until the test ends it.
@MainActor
final class TestGate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var hasEnded = false

    func wait() async {
        guard !hasEnded else {
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func end() async {
        hasEnded = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
        await Task.yield()
    }
}
