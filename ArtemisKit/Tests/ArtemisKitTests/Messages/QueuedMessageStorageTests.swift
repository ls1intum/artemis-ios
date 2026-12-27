import os
import SwiftData
import XCTest
@testable import Messages

/// The queue of messages and replies moves to the schema that background sending needs without losing anything, and a
/// server whose cache expired keeps the messages that still wait to be sent.
@MainActor
final class QueuedMessageStorageTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        try await super.setUp()
        directory = FileManager.default.temporaryDirectory.appending(path: "QueuedMessageStorageTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        directory = nil
        try await super.tearDown()
    }

    func testTheStoreOfTheOldSchemaKeepsItsDraftsAndQueuedMessages() throws {
        let url = directory.appending(path: "Messages.store")
        try writeOldStore(at: url)

        let repository = try MessagesRepository(timeoutInSeconds: 3600, configuration: configuration(url), sessionOwner: nil)
        let queued = try repository.fetchQueuedMessages(host: "artemis.example")

        XCTAssertEqual(queued.map(\.text), ["message", "reply"])
        XCTAssertEqual(queued.map(\.route), [
            QueuedMessageRoute(kind: .message, courseId: 3, conversationId: 7),
            QueuedMessageRoute(kind: .reply(postId: 11), courseId: 3, conversationId: 7)
        ])
        XCTAssertTrue(queued.allSatisfy { $0.requestData == nil && $0.failedAttempts == 0 && !$0.hasFailedFinally })
        let clientIDs = queued.compactMap(\.clientID)
        XCTAssertEqual(Set(clientIDs).count, 2, "Every queued message gets an id of its own")
        let conversation = try repository.fetchConversation(host: "artemis.example", courseId: 3, conversationId: 7)
        XCTAssertEqual(conversation?.messageDraft, "draft")
        XCTAssertEqual(try repository.fetchMessage(host: "artemis.example", courseId: 3, conversationId: 7, messageId: 11)?.answerMessageDraft,
                       "answer draft")

        let reopened = try MessagesRepository(timeoutInSeconds: 3600, configuration: configuration(url), sessionOwner: nil)
        XCTAssertEqual(try reopened.fetchQueuedMessages(host: "artemis.example").compactMap(\.clientID), clientIDs,
                       "The ids stay the same when the store is opened again")
    }

    func testAnExpiredServerKeepsItsQueuedMessages() throws {
        let clock = StorageClock()
        let repository = try MessagesRepository(inMemory: true, now: { clock.now })
        try repository.insertConversationOfflineMessage(host: "artemis.example", courseId: 3, conversationId: 7, date: clock.now, text: "queued")
        try repository.insertConversation(host: "artemis.example", courseId: 3, conversationId: 8, messageDraft: "draft")

        clock.now = clock.now.addingTimeInterval(2 * 24 * 3600)

        XCTAssertEqual(try repository.fetchQueuedMessages(host: "artemis.example").map(\.text), ["queued"])
        XCTAssertNotNil(try repository.fetchServer(host: "artemis.example"))
    }

    func testAnExpiredServerWithAQueuedReplyIsKept() throws {
        let clock = StorageClock()
        let repository = try MessagesRepository(inMemory: true, now: { clock.now })
        try repository.insertMessageOfflineAnswer(host: "artemis.example", courseId: 3, conversationId: 7, messageId: 11, date: clock.now, text: "reply")

        clock.now = clock.now.addingTimeInterval(2 * 24 * 3600)

        XCTAssertEqual(try repository.fetchQueuedMessages(host: "artemis.example").map(\.text), ["reply"])
    }

    func testAnExpiredServerWithoutQueuedMessagesIsRemoved() throws {
        let clock = StorageClock()
        let repository = try MessagesRepository(inMemory: true, now: { clock.now })
        try repository.insertConversation(host: "artemis.example", courseId: 3, conversationId: 8, messageDraft: "draft")

        clock.now = clock.now.addingTimeInterval(2 * 24 * 3600)

        XCTAssertNil(try repository.fetchServer(host: "artemis.example"))
    }

    // MARK: - Helpers

    private func configuration(_ url: URL) -> ModelConfiguration {
        ModelConfiguration(schema: Schema(versionedSchema: SchemaV2.self), url: url)
    }

    /// Writes a store as the app before background sending did, with a queued message, a queued reply and drafts.
    private func writeOldStore(at url: URL) throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self),
                                           configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), url: url))
        let context = ModelContext(container)
        let server = SchemaV1.Server(host: "artemis.example", lastAccessDate: .now)
        let course = SchemaV1.Course(server: server, courseId: 3)
        let conversation = SchemaV1.Conversation(course: course, conversationId: 7, messageDraft: "draft")
        let message = SchemaV1.Message(conversation: conversation, messageId: 11, answerMessageDraft: "answer draft")
        context.insert(server)
        context.insert(course)
        context.insert(conversation)
        context.insert(message)
        context.insert(SchemaV1.ConversationOfflineMessage(conversation: conversation, date: Date(timeIntervalSince1970: 1), text: "message"))
        context.insert(SchemaV1.MessageOfflineAnswer(message: message, date: Date(timeIntervalSince1970: 2), text: "reply"))
        try context.save()
    }
}

/// The clock of the cache, which a test moves forward.
private final class StorageClock: Sendable {
    private let current = OSAllocatedUnfairLock(initialState: Date.now)

    var now: Date {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }
}
