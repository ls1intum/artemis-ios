import APIClient
import Common
import SharedModels
import UserStore
import XCTest
@testable import Messages

/// The read of a conversation that the list sends is sent only with the credentials of the session the list was opened
/// in, so that a read that is still running when another account logs in is not sent with that account.
@MainActor
final class ConversationListReadSessionTests: XCTestCase {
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

    /// Reads a conversation from the list and reports how `APIClient` answered a request made inside the read.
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
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course,
                                               messagesService: ConversationReadService(calls: calls),
                                               isReading: { _ in true },
                                               currentUserId: { 1 },
                                               loginSession: session)

        await model.readConversation(id: MessagesServiceStub.conversation.id)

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
