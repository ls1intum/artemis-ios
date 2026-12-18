import APIClient
import Common
import SharedModels
import UserStore
import XCTest
@testable import Messages

/// The read of a message seen in a conversation is sent only with the credentials of the session it was opened in.
@MainActor
final class ConversationLiveReadSessionTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        _ = try XCTUnwrap(UserSessionFactory.shared.institution?.baseURL?.host(), "The tests need the host of a server")
        RecordingURLProtocol.reset()
        URLProtocol.registerClass(RecordingURLProtocol.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(RecordingURLProtocol.self)
        RecordingURLProtocol.reset()
        try await super.tearDown()
    }

    /// Sends the read and reports how `APIClient` answered a request made inside it.
    private func readRefusal(sessionID: UUID?) async throws -> APIClientError? {
        let calls = ConversationReadCalls(before: [], after: [])
        var refusal: APIClientError?
        calls.onRead = {
            if case .failure(let error) = await APIClient().sendRequest(SessionProbeRequest()) {
                refusal = error
            }
        }
        let session = LoginSessionStub()
        session.sessionID = sessionID
        let model = try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: ConversationReadService(calls: calls),
            loginSession: session,
            skipLoadingData: true,
            isReading: { _ in true },
            currentUserId: { 1 },
            readsVisibleMessages: true,
            subscribeToSocket: false)
        var message = Message(id: 70)
        message.author = ConversationUser(id: 2)
        message.conversation = MessagesServiceStub.conversation

        model.readIfReading(MessageWebsocketDTO(post: message, action: .create, notification: nil))
        await model.readTask?.value

        XCTAssertEqual(calls.readConversations, [MessagesServiceStub.conversation.id])
        return refusal
    }

    func testReadOfAnotherSessionIsNotSent() async throws {
        // A fresh id is never the shared session, so `APIClient` must refuse the request without sending it.
        let refusal = try await readRefusal(sessionID: UUID())

        XCTAssertEqual(refusal, .sessionEnded)
        XCTAssertEqual(RecordingURLProtocol.requests, [], "A read must never be sent with the next account")
    }

    func testReadOfNoSessionIsNotSent() async throws {
        let refusal = try await readRefusal(sessionID: nil)

        XCTAssertEqual(refusal, .sessionEnded)
        XCTAssertEqual(RecordingURLProtocol.requests, [])
    }
}
