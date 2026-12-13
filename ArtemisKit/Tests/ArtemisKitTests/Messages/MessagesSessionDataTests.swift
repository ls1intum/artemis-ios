import Foundation
import SwiftData
import XCTest
@testable import Messages

/// Drafts and queued messages were kept after a logout and were shown to, or sent by, the next account.
@MainActor
final class MessagesSessionDataTests: XCTestCase {
    /// Unique per test, so the draft revisions that the repository keeps for the whole process never meet another test.
    private let host = "\(UUID().uuidString).example.org"
    private let courseId = 1
    private let conversationId = 2
    private let messageId = 3

    private var currentSessionID: UUID?
    private var ownerStore: UserDefaults!
    private var ownerStoreName = ""
    private var storeDirectory: URL?

    override func setUpWithError() throws {
        try super.setUpWithError()
        currentSessionID = UUID()
        ownerStoreName = "MessagesSessionDataTests-\(UUID().uuidString)"
        ownerStore = try XCTUnwrap(UserDefaults(suiteName: ownerStoreName))
    }

    override func tearDownWithError() throws {
        ownerStore.removePersistentDomain(forName: ownerStoreName)
        ownerStore = nil
        if let storeDirectory {
            try FileManager.default.removeItem(at: storeDirectory)
        }
        try super.tearDownWithError()
    }

    func testEndOfTheSessionRemovesItsDraftsAndQueuedMessages() throws {
        let endedSessionID = try XCTUnwrap(currentSessionID)
        let url = try makeStoreURL()
        try fill(makeRepository(configuration: ModelConfiguration(url: url)))

        MessagesSessionData.removeData(ofEndedSession: endedSessionID,
                                       from: try makeRepository(configuration: ModelConfiguration(url: url)))

        // Read without the owner check, which would also hide the data of an ended session: the data itself is gone.
        try assertEmpty(makeUnownedRepository(url: url))
    }

    func testEndOfAnEarlierSessionKeepsTheDataOfTheNewerSession() throws {
        let url = try makeStoreURL()
        try fill(makeRepository(configuration: ModelConfiguration(url: url)))

        // The end handler of an earlier session can run after the next login already stored data.
        MessagesSessionData.removeData(ofEndedSession: UUID(),
                                       from: try makeRepository(configuration: ModelConfiguration(url: url)))

        try assertHoldsData(makeRepository(configuration: ModelConfiguration(url: url)))
    }

    func testDataOfASessionThatEndedWithoutCleanupIsRemovedOnTheNextAccess() throws {
        let repository = try makeRepositoryWithData()

        // The app ended before the end of the session could remove the data, and another login followed.
        currentSessionID = UUID()

        try assertEmpty(repository)
    }

    func testDataIsRemovedWhileLoggedOut() throws {
        let repository = try makeRepositoryWithData()

        currentSessionID = nil

        try assertEmpty(repository)
    }

    func testDataStoredWhileLoggedOutIsRemovedAtTheNextLogin() throws {
        currentSessionID = nil
        let repository = try MessagesRepository(inMemory: true, sessionOwner: sessionOwner)
        try fill(repository)

        currentSessionID = UUID()

        try assertEmpty(repository)
    }

    func testDataWithoutOwnerIsRemoved() throws {
        let repository = try makeRepositoryWithData()

        // Data stored by a version without login sessions may belong to any earlier account.
        ownerStore.removePersistentDomain(forName: ownerStoreName)

        try assertEmpty(repository)
    }

    func testDataStaysWithinItsSession() throws {
        let repository = try makeRepositoryWithData()

        try assertHoldsData(repository)
    }

    func testFailedRemovalDoesNotHandTheDataToTheNextSession() throws {
        let url = try makeStoreURL()
        try fill(makeRepository(configuration: ModelConfiguration(url: url)))

        currentSessionID = UUID()
        let readOnly = try makeRepository(configuration: ModelConfiguration(url: url, allowsSave: false))
        XCTAssertThrowsError(try readOnly.currentDraft(for: draftKey), "The removal cannot be saved")

        try assertEmpty(makeRepository(configuration: ModelConfiguration(url: url)))
    }

    private var draftKey: MessagesRepository.DraftKey {
        .init(host: host, courseId: courseId, conversationId: conversationId)
    }

    private var sessionOwner: MessagesRepository.SessionOwner {
        .init(currentSessionID: { [weak self] in self?.currentSessionID }, store: ownerStore)
    }

    private func makeStoreURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        storeDirectory = directory
        return directory.appendingPathComponent("messages.store")
    }

    private func makeUnownedRepository(url: URL) throws -> MessagesRepository {
        try MessagesRepository(timeoutInSeconds: 24 * 60 * 60, configuration: ModelConfiguration(url: url), sessionOwner: nil)
    }

    private func makeRepository(configuration: ModelConfiguration) throws -> MessagesRepository {
        try MessagesRepository(timeoutInSeconds: 24 * 60 * 60, configuration: configuration, sessionOwner: sessionOwner)
    }

    private func makeRepositoryWithData() throws -> MessagesRepository {
        let repository = try MessagesRepository(inMemory: true, sessionOwner: sessionOwner)
        try fill(repository)
        return repository
    }

    private func fill(_ repository: MessagesRepository) throws {
        try repository.insertConversation(host: host, courseId: courseId, conversationId: conversationId, messageDraft: "draft")
        try repository.insertConversationOfflineMessage(host: host, courseId: courseId, conversationId: conversationId,
                                                        date: .distantPast, text: "queued")
        try repository.insertMessage(host: host, courseId: courseId, conversationId: conversationId, messageId: messageId,
                                     answerMessageDraft: "answer")
    }

    private func assertHoldsData(_ repository: MessagesRepository, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(try repository.currentDraft(for: draftKey), "draft", file: file, line: line)
        XCTAssertEqual(try repository.fetchConversationOfflineMessages(host: host, courseId: courseId,
                                                                       conversationId: conversationId).count,
                       1, file: file, line: line)
    }

    private func assertEmpty(_ repository: MessagesRepository, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(try repository.currentDraft(for: draftKey), "", file: file, line: line)
        XCTAssertEqual(try repository.currentDraft(for: .init(host: host, courseId: courseId, conversationId: conversationId,
                                                              messageId: messageId)),
                       "", file: file, line: line)
        XCTAssertTrue(try repository.fetchConversationOfflineMessages(host: host, courseId: courseId,
                                                                      conversationId: conversationId).isEmpty,
                      file: file, line: line)
    }
}
