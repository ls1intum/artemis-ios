import APIClient
import Common
import Foundation
import SharedModels
import UserStore
import XCTest
@testable import Messages

/// One attempt sends a message once, also if the answer of the server gets lost, and only an answer that proves that
/// the server did not create the message lets the sender repeat it (NET-9).
@MainActor
final class QueuedMessageTransportTests: XCTestCase {
    private var server: MediaHTTPFixture!
    private var institution: InstitutionIdentifier?
    private let messages = QueuedMessageRoute(kind: .message, courseId: 3, conversationId: 7)
    private let replies = QueuedMessageRoute(kind: .reply(postId: 11), courseId: 3, conversationId: 7)

    override func setUp() async throws {
        try await super.setUp()
        server = try await MediaHTTPFixture.start()
        institution = UserSessionFactory.shared.institution
        UserSessionFactory.shared.saveInstitution(identifier: .custom(server.base))
    }

    override func tearDown() async throws {
        UserSessionFactory.shared.saveInstitution(identifier: institution)
        server.stop()
        server = nil
        try await super.tearDown()
    }

    /// The background session that sent the messages before repeated the upload in this case, up to several times.
    func testAMessageWhoseAnswerGetsLostIsSentOnceAndIsUncertain() async throws {
        server.losesAnswers = true

        let attempt = try await APIClientQueuedMessageTransport().attempt(message("queued"), to: messages)
        // The background session repeated the upload for the first time after one second.
        try await Task.sleep(for: .seconds(3))

        XCTAssertEqual(attempt.result, .uncertain)
        XCTAssertEqual(server.requests.filter { $0.hasPrefix("POST ") }.count, 1)
    }

    func testACreatedMessageAndReplyAreSent() async throws {
        server.respond("/\(messages.resourceName)", body: #"{"id":5,"content":"queued"}"#, mime: "application/json", status: 201)
        server.respond("/\(replies.resourceName)", body: #"{"id":6}"#, mime: "application/json", status: 201)
        let transport = APIClientQueuedMessageTransport()

        let message = try await transport.attempt(message("queued"), to: messages)
        let reply = await transport.attempt(try QueuedMessageRequestBody.reply(courseId: 3, post: Message(id: 11), text: "reply"), to: replies)

        XCTAssertEqual(message.result, .sent)
        XCTAssertEqual(message.message?.id, 5)
        XCTAssertEqual(reply.result, .sent)
    }

    func testAnAnswerThatIsNotTheCreatedPostIsUncertain() async throws {
        server.respond("/\(messages.resourceName)", body: "<html></html>", mime: "text/html")
        server.respond("/\(replies.resourceName)", body: "<html></html>", mime: "text/html")
        let transport = APIClientQueuedMessageTransport()

        let message = try await transport.attempt(message("queued"), to: messages)
        let reply = await transport.attempt(try QueuedMessageRequestBody.reply(courseId: 3, post: Message(id: 11), text: "reply"), to: replies)

        XCTAssertEqual(message.result, .uncertain)
        XCTAssertEqual(reply.result, .uncertain)
    }

    func testARejectedMessageFailsFinally() async throws {
        server.respond("/\(messages.resourceName)", body: #"{"title":"Forbidden","status":403}"#, mime: "application/json", status: 403)

        let attempt = try await APIClientQueuedMessageTransport().attempt(message("queued"), to: messages)

        XCTAssertEqual(attempt.result, .notSent(isFinal: true))
    }

    func testTheStoredRequestIsSentUnchanged() throws {
        let stored = try message("queued")
        let request = try JSONDecoder().decode(MessagesServiceImpl.SendMessageRequest.self, from: stored)
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? NSDictionary

        XCTAssertEqual(sent, try JSONSerialization.jsonObject(with: stored) as? NSDictionary)
    }

    func testOnlyProofThatTheMessageWasNotCreatedAllowsAnotherAttempt() {
        func result(_ statusCode: Int) -> QueuedMessageSendResult {
            var error = UserFacingError(title: "Error")
            error.status = statusCode
            return QueuedMessageSendResult(.jhipsterError(error: error))
        }
        func result(_ code: URLError.Code) -> QueuedMessageSendResult {
            QueuedMessageSendResult(.networkError(error: URLError(code)))
        }
        for code in [408, 429, 503] {
            XCTAssertEqual(result(code), .notSent(isFinal: false), "\(code)")
        }
        for code in [500, 502, 504] {
            XCTAssertEqual(result(code), .uncertain, "\(code)")
        }
        XCTAssertEqual(result(404), .notSent(isFinal: true))
        XCTAssertEqual(result(401), .unauthorized)
        // Without an error of the server, `APIClient` only passes on some codes; an unknown one proves nothing.
        XCTAssertEqual(QueuedMessageSendResult(.httpURLResponseError(statusCode: .forbidden, artemisError: nil)), .notSent(isFinal: true))
        XCTAssertEqual(QueuedMessageSendResult(.httpURLResponseError(statusCode: nil, artemisError: nil)), .uncertain)
        XCTAssertEqual(result(URLError.Code.notConnectedToInternet), .notTransmitted)
        XCTAssertEqual(result(URLError.Code.cannotConnectToHost), .notSent(isFinal: false))
        XCTAssertEqual(result(URLError.Code.networkConnectionLost), .uncertain)
        XCTAssertEqual(result(URLError.Code.timedOut), .uncertain)
        XCTAssertEqual(result(URLError.Code.cancelled), .uncertain)
        XCTAssertEqual(QueuedMessageSendResult(.sessionEnded), .notTransmitted)
    }

    private func message(_ text: String) throws -> Data {
        try QueuedMessageRequestBody.message(courseId: 3, conversation: .channel(conversation: .mock), text: text)
    }
}
