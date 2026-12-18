import APIClient
import Common
import Observation
import SharedModels
import XCTest
@testable import Messages

/// A message that failed to send while offline waited for a tap on retry, even after the connection was back.
/// It is now sent again once the websocket reconnects, in the order of the queue, never twice at once, and never for
/// a session that ended.
@MainActor
final class OfflineMessageResendTests: XCTestCase {
    private let courseId = 365_302
    private var session: LoginSessionStub!
    private var repository: MessagesRepository!
    private var states: AsyncStream<ArtemisStompConnectionState>.Continuation!
    private var stateStream: AsyncStream<ArtemisStompConnectionState>!
    private var sender: SendRecorder!

    override func setUp() async throws {
        try await super.setUp()
        session = LoginSessionStub()
        repository = try MessagesRepository(inMemory: true)
        (stateStream, states) = AsyncStream.makeStream(of: ArtemisStompConnectionState.self)
        sender = SendRecorder()
    }

    override func tearDown() async throws {
        states.finish()
        session = nil
        repository = nil
        states = nil
        stateStream = nil
        sender = nil
        try await super.tearDown()
    }

    func testFailedMessageIsSentAgainWhenTheConnectionReturns() async throws {
        let (model, conversation) = try makeOfflineModel(texts: ["first", "second"])
        sender.results = [.failure(error: UserFacingError(title: "offline")), .done(response: Message(id: 1))]
        await model.sendMessage()
        XCTAssertTrue(model.taskDidFail)

        states.yield(.connected)
        states.yield(.disconnected)
        states.yield(.connecting)
        states.yield(.connected)
        states.finish()
        await model.resendAfterReconnects()

        XCTAssertEqual(sender.texts, ["first", "first"], "Only the first message of the queue is sent, once per reconnect")
        XCTAssertEqual(conversation.offlineMessages.map(\.text), ["second"], "The queue moves on to the next message")
    }

    func testCurrentConnectionIsNoReconnect() async throws {
        let (model, _) = try makeOfflineModel(texts: ["first"])
        sender.results = [.failure(error: UserFacingError(title: "offline"))]
        await model.sendMessage()

        states.yield(.connected)
        states.finish()
        await model.resendAfterReconnects()

        XCTAssertEqual(sender.texts, ["first"], "The first state is the current one; the retry button stays for it")
    }

    func testResendWhileTheRetryIsSendingSendsOnce() async throws {
        let (model, conversation) = try makeOfflineModel(texts: ["first"])
        sender.results = [.failure(error: UserFacingError(title: "offline")), .done(response: Message(id: 1))]
        await model.sendMessage()
        sender.holdsNextSend = true

        try XCTUnwrap(model.retryButtonAction)()
        await waitUntil("the retry is sending") { [sender = sender!] in sender.texts.count == 2 }
        states.yield(.disconnected)
        states.yield(.connected)
        states.finish()
        await model.resendAfterReconnects()
        sender.release()
        _ = try await model.task?.value

        XCTAssertEqual(sender.texts, ["first", "first"], "The message must not be sent twice")
        XCTAssertTrue(conversation.offlineMessages.isEmpty)
    }

    func testRetryWhileTheResendIsSendingSendsOnce() async throws {
        let (model, conversation) = try makeOfflineModel(texts: ["first"])
        sender.results = [.failure(error: UserFacingError(title: "offline")), .done(response: Message(id: 1))]
        await model.sendMessage()
        sender.holdsNextSend = true

        states.yield(.disconnected)
        states.yield(.connected)
        states.finish()
        let resend = Task { await model.resendAfterReconnects() }
        await waitUntil("the resend is sending") { [sender = sender!] in sender.texts.count == 2 }
        try XCTUnwrap(model.retryButtonAction)()
        _ = try await model.task?.value
        sender.release()
        await resend.value

        XCTAssertEqual(sender.texts, ["first", "first"], "The message must not be sent twice")
        XCTAssertTrue(conversation.offlineMessages.isEmpty)
    }

    func testNoResendAfterTheSessionChanged() async throws {
        let (model, conversation) = try makeOfflineModel(texts: ["first"])
        sender.results = [.failure(error: UserFacingError(title: "offline")), .done(response: Message(id: 1))]
        await model.sendMessage()

        session.sessionID = UUID()
        states.yield(.disconnected)
        states.yield(.connected)
        states.finish()
        await model.resendAfterReconnects()

        XCTAssertEqual(sender.texts, ["first"], "A message of an ended session must not be sent again")
        XCTAssertEqual(conversation.offlineMessages.map(\.text), ["first"])
    }

    // MARK: - Helpers

    private func makeOfflineModel(texts: [String])
    throws -> (offline: ConversationOfflineSectionModel, conversation: ConversationViewModel) {
        let conversation = ConversationViewModel(
            course: CourseForOverviewDTO(course: Course(id: courseId, courseInformationSharingConfiguration: .communicationAndMessaging)),
            conversation: Conversation(conversation: Channel(id: Int64(courseId)))!,
            messagesRepository: repository,
            messagesService: MessagesServiceStub(),
            loginSession: session,
            skipLoadingData: true)
        conversation.offlineMessages = try texts.enumerated().map { index, text in
            try repository.insertConversationOfflineMessage(host: "artemis.example.org", courseId: courseId, conversationId: courseId,
                                                            date: Date(timeIntervalSince1970: TimeInterval(index)), text: text)
        }
        var service = DraftMessagesService(answer: { _ in .loading })
        service.send = { [sender = sender!] text in
            await sender.send(text)
        }
        let model = ConversationOfflineSectionModel(course: conversation.course,
                                                    conversation: conversation.conversation,
                                                    message: try XCTUnwrap(conversation.offlineMessages.first),
                                                    messageQueue: conversation.offlineMessages.dropFirst(),
                                                    delegate: ConversationOfflineSectionModelDelegate(conversation),
                                                    messagesService: service,
                                                    sessionID: session.sessionID,
                                                    connectionStates: { [stateStream = stateStream!] in stateStream })
        return (model, conversation)
    }
}

/// Records the sent texts and answers with the given results in order. Can hold a send until the test releases it.
@MainActor
@Observable
private final class SendRecorder {
    private(set) var texts: [String] = []
    @ObservationIgnored var results: [DataState<Message>] = []
    @ObservationIgnored var holdsNextSend = false
    @ObservationIgnored private var held: CheckedContinuation<Void, Never>?

    func send(_ text: String) async -> DataState<Message> {
        texts.append(text)
        let result = results.isEmpty ? .loading : results.removeFirst()
        if holdsNextSend {
            holdsNextSend = false
            await withCheckedContinuation { held = $0 }
        }
        return result
    }

    func release() {
        held?.resume()
        held = nil
    }
}
