import UIKit
import XCTest
@testable import Messages

/// Actions from notifications used to report completion to iOS before their request finished, so a reply sent from a
/// locked device could be lost when the app was suspended. The operation finishes once, keeps an unsent reply as a
/// draft exactly once, and removes that draft again if the reply arrived after all.
@MainActor
final class NotificationActionOperationTests: XCTestCase {

    private let key = MessagesRepository.DraftKey(host: "artemis.example", courseId: 3, conversationId: 275, messageId: 51)
    private let loginSession = LoginSessionStub()

    private var session: NotificationActionSession {
        NotificationActionSession(loginSession)
    }

    private func makeRepository() throws -> MessagesRepository {
        try MessagesRepository(inMemory: true)
    }

    private func operation(repository: MessagesRepository,
                           reply: String = "reply",
                           finalized: @escaping () -> Void = {}) -> NotificationActionOperation {
        let operation = NotificationActionOperation(repository: repository, session: session, finalize: finalized)
        operation.keepOnFailure { repository in
            try? repository.appendAnswerDraft(reply, for: self.key)
        }
        return operation
    }

    // MARK: - Finishing

    func testSuccessFinishesWithoutDraft() throws {
        let repository = try makeRepository()
        var finalizations = 0
        let operation = operation(repository: repository) { finalizations += 1 }
        operation.finish(.sent)
        XCTAssertEqual(finalizations, 1)
        XCTAssertEqual(try repository.currentDraft(for: key), "")
    }

    func testFailureKeepsOneDraft() throws {
        let repository = try makeRepository()
        let operation = operation(repository: repository)
        operation.finish(.failed)
        XCTAssertEqual(try repository.currentDraft(for: key), "reply")
    }

    func testExpiryKeepsOneDraftAndFinishes() throws {
        let repository = try makeRepository()
        var finalizations = 0
        let operation = operation(repository: repository) { finalizations += 1 }
        operation.finish(.unconfirmed)
        XCTAssertEqual(finalizations, 1)
        XCTAssertEqual(try repository.currentDraft(for: key), "reply")
    }

    func testFailureAfterExpiryKeepsOnlyOneDraft() throws {
        let repository = try makeRepository()
        var finalizations = 0
        let operation = operation(repository: repository) { finalizations += 1 }
        operation.finish(.unconfirmed)
        operation.finish(.failed)
        XCTAssertEqual(finalizations, 1)
        XCTAssertEqual(try repository.currentDraft(for: key), "reply")
    }

    func testSuccessAfterExpiryRemovesTheKeptDraft() throws {
        let repository = try makeRepository()
        let operation = operation(repository: repository)
        operation.finish(.unconfirmed)
        operation.finish(.sent)
        XCTAssertEqual(try repository.currentDraft(for: key), "")
    }

    func testRetypedIdenticalDraftIsKeptAfterLateSuccess() throws {
        let repository = try makeRepository()
        let operation = operation(repository: repository)
        operation.finish(.unconfirmed)
        try repository.insertMessage(host: key.host, courseId: key.courseId, conversationId: key.conversationId,
                                     messageId: 51, answerMessageDraft: "")
        try repository.insertMessage(host: key.host, courseId: key.courseId, conversationId: key.conversationId,
                                     messageId: 51, answerMessageDraft: "reply")
        operation.finish(.sent)
        XCTAssertEqual(try repository.currentDraft(for: key), "reply")
    }

    func testDifferentDraftWithSameEndingIsKeptAfterLateSuccess() throws {
        let repository = try makeRepository()
        let operation = operation(repository: repository)
        operation.finish(.unconfirmed)
        try repository.insertMessage(host: key.host, courseId: key.courseId, conversationId: key.conversationId,
                                     messageId: 51, answerMessageDraft: "other reply")
        operation.finish(.sent)
        XCTAssertEqual(try repository.currentDraft(for: key), "other reply")
    }

    func testLaterNotificationReplyIsKeptAfterLateSuccess() throws {
        let repository = try makeRepository()
        let first = operation(repository: repository, reply: "first")
        first.finish(.unconfirmed)
        let second = operation(repository: repository, reply: "second")
        second.finish(.failed)
        first.finish(.sent)
        XCTAssertEqual(try repository.currentDraft(for: key), "first\n\nsecond")
    }

    func testActionWithoutDraftOnlyFinishes() throws {
        let repository = try makeRepository()
        var finalizations = 0
        let operation = NotificationActionOperation(repository: repository, session: session) { finalizations += 1 }
        operation.finish(.done)
        operation.finish(.unconfirmed)
        XCTAssertEqual(finalizations, 1)
        XCTAssertEqual(try repository.currentDraft(for: key), "")
    }

    // MARK: - Draft appending

    func testTwoFailedRepliesAreBothKept() throws {
        let repository = try makeRepository()
        operation(repository: repository, reply: "one").finish(.failed)
        operation(repository: repository, reply: "two").finish(.failed)
        XCTAssertEqual(try repository.currentDraft(for: key), "one\n\ntwo")
    }

    func testExistingComposerDraftIsPreserved() throws {
        let repository = try makeRepository()
        try repository.insertMessage(host: key.host, courseId: key.courseId, conversationId: key.conversationId,
                                     messageId: 51, answerMessageDraft: "typed in the app")
        operation(repository: repository).finish(.failed)
        XCTAssertEqual(try repository.currentDraft(for: key), "typed in the app\n\nreply")
    }

    // MARK: - Running with a background task

    private final class BackgroundTasks {
        var expirationHandler: (() -> Void)?
        var ended: [UIBackgroundTaskIdentifier] = []
        let identifier: UIBackgroundTaskIdentifier

        init(granted: Bool) {
            identifier = granted ? UIBackgroundTaskIdentifier(rawValue: 7) : .invalid
        }
    }

    private func run(_ action: NotificationAction,
                     repository: MessagesRepository,
                     tasks: BackgroundTasks,
                     completed: @escaping () -> Void) {
        NotificationActionOperation.run(action,
                                        repository: repository,
                                        completionHandler: completed,
                                        beginBackgroundTask: { handler in
                                            tasks.expirationHandler = handler
                                            return tasks.identifier
                                        },
                                        endBackgroundTask: { tasks.ended.append($0) })
    }

    private func reply(_ text: String, outcome: AsyncStream<NotificationActionOperation.Outcome>) -> NotificationAction {
        NotificationAction(session: session, keep: { repository in
            try? repository.appendAnswerDraft(text, for: self.key)
        }, perform: {
            for await result in outcome { return result }
            return .failed
        })
    }

    func testCompletesAfterTheActionAndEndsTheTaskOnce() async throws {
        let repository = try makeRepository()
        let tasks = BackgroundTasks(granted: true)
        let outcome = AsyncStream<NotificationActionOperation.Outcome>.makeStream()
        var completions = 0
        let completed = expectation(description: "completed")
        run(reply("reply", outcome: outcome.stream), repository: repository, tasks: tasks) {
            completions += 1
            completed.fulfill()
        }
        XCTAssertEqual(completions, 0)
        outcome.continuation.yield(.sent)
        await fulfillment(of: [completed], timeout: 5)
        XCTAssertEqual(completions, 1)
        XCTAssertEqual(tasks.ended, [tasks.identifier])
        XCTAssertEqual(try repository.currentDraft(for: key), "")
    }

    func testExpiryBeforeTheActionStartsKeepsTheReply() throws {
        let repository = try makeRepository()
        let tasks = BackgroundTasks(granted: true)
        var completions = 0
        run(reply("reply", outcome: AsyncStream { _ in }), repository: repository, tasks: tasks) { completions += 1 }
        tasks.expirationHandler?()
        XCTAssertEqual(completions, 1)
        XCTAssertEqual(tasks.ended, [tasks.identifier])
        XCTAssertEqual(try repository.currentDraft(for: key), "reply")
    }

    func testRefusedBackgroundTimeKeepsTheReplyAndCompletes() async throws {
        let repository = try makeRepository()
        let tasks = BackgroundTasks(granted: false)
        let outcome = AsyncStream<NotificationActionOperation.Outcome>.makeStream()
        var completions = 0
        run(reply("reply", outcome: outcome.stream), repository: repository, tasks: tasks) { completions += 1 }
        XCTAssertEqual(completions, 1)
        XCTAssertTrue(tasks.ended.isEmpty)
        XCTAssertEqual(try repository.currentDraft(for: key), "reply")
        let key = key
        let draftRemoved = expectation(for: NSPredicate { _, _ in
            MainActor.assumeIsolated { (try? repository.currentDraft(for: key))?.isEmpty == true }
        }, evaluatedWith: nil)
        outcome.continuation.yield(.sent)
        await fulfillment(of: [draftRemoved], timeout: 5)
        XCTAssertEqual(completions, 1)
    }
}
