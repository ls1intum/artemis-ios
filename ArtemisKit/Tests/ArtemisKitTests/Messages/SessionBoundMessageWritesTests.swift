import APIClient
import Common
import SharedModels
import UserStore
import XCTest
@testable import Messages

/// Work of a login session kept writing and sending after the session ended: the composer stored its draft when the
/// logout removed it from the screen, a message could be queued for the next account, a queued message was sent with
/// the credentials of the next account, and a send that returned late removed it from a queue the session end cleared.
@MainActor
final class SessionBoundMessageWritesTests: XCTestCase {
    private let courseId = 365_301
    private var session: LoginSessionStub!
    private var repository: MessagesRepository!

    override func setUp() async throws {
        try await super.setUp()
        // Without a host the composer stores nothing, and the tests that expect nothing to be stored would prove nothing.
        _ = try XCTUnwrap(UserSessionFactory.shared.institution?.baseURL?.host(), "The tests need the host of a server")
        session = LoginSessionStub()
        repository = try MessagesRepository(inMemory: true)
        RecordingURLProtocol.reset()
        URLProtocol.registerClass(RecordingURLProtocol.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(RecordingURLProtocol.self)
        RecordingURLProtocol.reset()
        session = nil
        repository = nil
        try await super.tearDown()
    }

    func testDraftIsNotStoredAfterTheSessionEnded() throws {
        let viewModel = makeComposer()
        viewModel.performOnAppear()

        session.sessionID = nil
        viewModel.text = "typed by the previous account"
        viewModel.performOnDisappear()

        XCTAssertEqual(try repository.currentDraft(for: draftKey), "")
    }

    func testDraftIsNotStoredWhenTheNextSessionBegan() throws {
        let viewModel = makeComposer()
        viewModel.performOnAppear()

        session.sessionID = UUID()
        try repository.insertConversation(host: host, courseId: courseId, conversationId: courseId,
                                          messageDraft: "typed by the next account")
        viewModel.text = "typed by the previous account"
        viewModel.performOnDisappear()

        XCTAssertEqual(try repository.currentDraft(for: draftKey), "typed by the next account")
    }

    func testDiscardOfAnEndedSessionKeepsTheDraftsOfTheNextSession() throws {
        let configurations: [SendMessageViewModel.Configuration] = [.message, .answerMessage(Message(id: 51), {})]
        for configuration in configurations {
            session.sessionID = UUID()
            try repository.insertConversation(host: host, courseId: courseId, conversationId: courseId, messageDraft: "# Draft")
            try repository.insertMessage(host: host, courseId: courseId, conversationId: courseId, messageId: 51,
                                         answerMessageDraft: "# Draft")
            let viewModel = makeComposer(configuration: configuration)
            viewModel.performOnAppear()
            XCTAssertTrue(viewModel.canDiscardUnsupportedDraft)

            session.sessionID = UUID()
            try repository.insertConversation(host: host, courseId: courseId, conversationId: courseId,
                                              messageDraft: "# By the next account")
            try repository.insertMessage(host: host, courseId: courseId, conversationId: courseId, messageId: 51,
                                         answerMessageDraft: "# By the next account")
            viewModel.discardUnsupportedDraft()

            XCTAssertEqual(try repository.fetchConversation(host: host, courseId: courseId, conversationId: courseId)?.messageDraft,
                           "# By the next account")
            XCTAssertEqual(try repository.fetchMessage(host: host, courseId: courseId, conversationId: courseId,
                                                       messageId: 51)?.answerMessageDraft,
                           "# By the next account")
        }
    }

    func testComposerOfNoSessionStoresNoDraft() throws {
        session.sessionID = nil
        let viewModel = makeComposer()
        viewModel.performOnAppear()

        viewModel.text = "typed while logged out"
        viewModel.performOnDisappear()

        XCTAssertEqual(try repository.currentDraft(for: draftKey), "")
    }

    func testDraftIsStoredWhileTheSessionLasts() throws {
        let viewModel = makeComposer()
        viewModel.performOnAppear()
        viewModel.text = "typed"

        viewModel.performOnDisappear()

        XCTAssertEqual(try repository.currentDraft(for: draftKey), "typed")
    }

    func testSendThatReturnsAfterTheSessionEndedKeepsTheDraft() async throws {
        try repository.insertConversation(host: host, courseId: courseId, conversationId: courseId, messageDraft: "sent")
        let viewModel = makeComposer(sendMessage: { [session] _ in
            // The next login began while the message was sent.
            session?.sessionID = UUID()
            return true
        })
        viewModel.performOnAppear()

        viewModel.didTapSendButton()
        await waitUntil("the send finished") { !viewModel.isLoading }

        XCTAssertEqual(try repository.currentDraft(for: draftKey), "sent")
    }

    func testMessageIsNotQueuedAfterTheSessionEnded() async throws {
        let viewModel = makeConversation()

        session.sessionID = UUID()
        let accepted = await SendMessageViewModelDelegate(viewModel).sendMessage("queued by the previous account")

        XCTAssertFalse(accepted)
        XCTAssertTrue(viewModel.offlineMessages.isEmpty)
        XCTAssertTrue(try repository.fetchConversationOfflineMessages(host: host, courseId: courseId, conversationId: courseId).isEmpty)
    }

    func testMessageIsQueuedWhileTheSessionLasts() async throws {
        let viewModel = makeConversation()

        let accepted = await SendMessageViewModelDelegate(viewModel).sendMessage("queued")

        XCTAssertTrue(accepted)
        XCTAssertEqual(viewModel.offlineMessages.map(\.text), ["queued"])
    }

    func testQueuedMessageOfAnEndedSessionIsNotSent() async throws {
        let probe = Probe()
        // The shared session is never this one, so `APIClient` must refuse the request without sending it.
        let model = try makeOfflineModel(sessionID: UUID(), send: { _ in
            await probe.send()
            return .loading
        })

        await model.offline.sendMessage()

        XCTAssertTrue(probe.wasRefusedAsEnded)
        XCTAssertEqual(RecordingURLProtocol.requests, [], "A queued message must never be sent with the next account")
    }

    func testQueuedMessageOfNoSessionIsNotSent() async throws {
        let probe = Probe()
        let model = try makeOfflineModel(sessionID: nil, send: { _ in
            await probe.send()
            return .loading
        })

        await model.offline.sendMessage()

        XCTAssertTrue(probe.wasRefusedAsEnded)
        XCTAssertEqual(RecordingURLProtocol.requests, [])
    }

    func testSendThatReturnsAfterTheSessionEndedLeavesTheQueueAlone() async throws {
        let model = try makeOfflineModel(sessionID: session.sessionID, send: { [session] _ in
            session?.sessionID = UUID()
            return .done(response: Message(id: 1))
        })

        await model.offline.sendMessage()

        XCTAssertEqual(model.conversation.offlineMessages.count, 1)
    }

    func testSentMessageLeavesTheQueueWhileTheSessionLasts() async throws {
        let model = try makeOfflineModel(sessionID: session.sessionID, send: { _ in
            .done(response: Message(id: 1))
        })

        await model.offline.sendMessage()

        XCTAssertTrue(model.conversation.offlineMessages.isEmpty)
    }

    // MARK: - Helpers

    private var host: String {
        // The composer and the conversation read the host of the signed-in server.
        UserSessionFactory.shared.institution?.baseURL?.host() ?? ""
    }

    private var draftKey: MessagesRepository.DraftKey {
        .init(host: host, courseId: courseId, conversationId: courseId)
    }

    private func makeComposer(configuration: SendMessageViewModel.Configuration = .message,
                              sendMessage: @escaping (String) async -> Bool = { _ in false }) -> SendMessageViewModel {
        SendMessageViewModel(
            course: CourseForOverviewDTO(course: Course(id: courseId, courseInformationSharingConfiguration: .communicationAndMessaging)),
            conversation: Conversation(conversation: Channel(id: Int64(courseId)))!,
            configuration: configuration,
            delegate: SendMessageViewModelDelegate(presentError: { _ in }, sendMessageWithResult: sendMessage),
            messagesRepository: repository,
            messagesService: MessagesServiceStub(),
            userSession: UserSessionFactory.shared,
            loginSession: session)
    }

    private func makeConversation() -> ConversationViewModel {
        ConversationViewModel(
            course: CourseForOverviewDTO(course: Course(id: courseId, courseInformationSharingConfiguration: .communicationAndMessaging)),
            conversation: Conversation(conversation: Channel(id: Int64(courseId)))!,
            messagesRepository: repository,
            messagesService: MessagesServiceStub(),
            loginSession: session,
            skipLoadingData: true)
    }

    private func makeOfflineModel(sessionID: UUID?,
                                  send: @escaping @Sendable (String) async -> DataState<Message>)
    throws -> (offline: ConversationOfflineSectionModel, conversation: ConversationViewModel) {
        let conversation = makeConversation()
        let message = try repository.insertConversationOfflineMessage(host: host, courseId: courseId, conversationId: courseId,
                                                                      date: .distantPast, text: "queued")
        conversation.offlineMessages = [message]
        var service = DraftMessagesService(answer: { _ in .loading })
        service.send = send
        let model = ConversationOfflineSectionModel(course: conversation.course,
                                                    conversation: conversation.conversation,
                                                    message: message,
                                                    messageQueue: [],
                                                    delegate: ConversationOfflineSectionModelDelegate(conversation),
                                                    messagesService: service,
                                                    sessionID: sessionID)
        return (model, conversation)
    }
}

@MainActor
private final class Probe {
    private var error: APIClientError?

    func send() async {
        if case .failure(let error) = await APIClient().sendRequest(SessionProbeRequest()) {
            self.error = error
        }
    }

    /// Whether `APIClient` refused the request because its login session is not the current one.
    var wasRefusedAsEnded: Bool {
        error == .sessionEnded
    }
}
