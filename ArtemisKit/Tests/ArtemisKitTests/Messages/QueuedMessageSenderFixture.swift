import Common
import SharedModels
import SwiftData
import XCTest
@testable import Messages

/// The sender under test with fake uploads, notifications and session, a fixed clock and a grace period that the test
/// ends.
@MainActor
final class QueuedMessageSenderFixture {
    let baseURL = URL(string: "https://artemis.example")!
    let host = "artemis.example"
    let courseId = 3
    let conversationId = 7

    let repository: MessagesRepository
    let uploader = QueuedMessageUploaderFake()
    let notifier = QueuedMessageNotifierFake()
    let session = LoginSessionStub()
    var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let grace = TestGate()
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
            uploader: uploader,
            notifier: notifier,
            loginSession: session,
            server: { [weak self, baseURL] in
                self?.isServerAvailable == true ? QueuedMessageServer(baseURL: baseURL, token: "token") : nil
            },
            loadConversations: { [weak self] _ in
                guard let self else {
                    return .loading
                }
                loads += 1
                return await loadConversations?() ?? conversations
            },
            now: { [weak self, clock] in self?.clock ?? clock },
            sleep: { [grace] _ in await grace.wait() },
            saveQueueChange: { [weak self] in
                guard let self, failsSaving else {
                    try self?.repository.saveQueueChange()
                    return
                }
                repository.container.mainContext.rollback()
                throw CocoaError(.fileWriteOutOfSpace)
            })
    }

    /// Queues a message whose stored request is its text, so a test reads the text from the upload; `hasRequest` is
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

    func uploadedTexts() -> [String] {
        uploader.uploads.map(text(of:))
    }

    func text(of upload: QueuedMessageUploaderFake.Upload) -> String {
        String(bytes: upload.body, encoding: .utf8) ?? ""
    }

    func outcome(statusCode: Int?,
                 body: String = #"{"id":1}"#,
                 error: URLError? = nil,
                 bytesSent: Int64 = 100,
                 wasRedirected: Bool = false) -> QueuedMessageUploadOutcome {
        QueuedMessageUploadOutcome(statusCode: statusCode, body: Data(body.utf8), error: error, bytesSent: bytesSent, wasRedirected: wasRedirected)
    }
}

/// Holds waiting work, such as the grace period for uploads of an earlier launch, until the test ends it.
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
