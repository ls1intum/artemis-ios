import APIClient
import Common
import SharedModels
import UserStore
import XCTest
@testable import Messages

/// The server marks single messages as unread and never a conversation, and rejects the messages of the signed-in user.
/// The list therefore marks the newest message of someone else, and offers this only for conversations where it shows.
@MainActor
final class MarkConversationAsUnreadTests: XCTestCase {

    private let userSession = UserSessionFactory.shared
    private let courseId = MessagesServiceStub.course.id
    private var savedUser: Data?
    private var wasLoggedIn = false

    private let ownId: Int64 = 1
    private let otherId: Int64 = 2

    /// Every test is logged in to account 1. The session of the test host stays as it was.
    override func setUp() async throws {
        savedUser = UserDefaults.standard.data(forKey: "User")
        wasLoggedIn = userSession.isLoggedIn
        if !wasLoggedIn {
            userSession.setUserLoggedIn(isLoggedIn: true)
        }
        let json = #"{"id":1,"login":"user1","name":"U","firstName":"U","email":"u@example.com","langKey":"en"}"#
        userSession.user = try JSONDecoder().decode(Account.self, from: Data(json.utf8))
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedUser, forKey: "User")
        if !wasLoggedIn {
            userSession.setUserLoggedIn(isLoggedIn: false)
        }
    }

    private func channel(id: Int64 = 7, unread: Int = 0, isMuted: Bool = false, isHidden: Bool = false, lastMessage: Date? = .now) -> Channel {
        var channel = Channel.mock
        channel.id = id
        channel.unreadMessagesCount = unread
        channel.isMuted = isMuted
        channel.isHidden = isHidden
        channel.lastMessageDate = lastMessage
        return channel
    }

    private func message(id: Int64, author: Int64, minute: Int) -> Message {
        var message = Message(id: id)
        message.author = ConversationUser(id: author)
        message.creationDate = Date(timeIntervalSince1970: 1_704_706_892 + Double(minute) * 60)
        return message
    }

    private func makeModel(messages: DataState<[Message]>, isOffline: Bool = false) -> (MessagesAvailableViewModel, ConversationReadCalls) {
        let before = [Conversation.channel(conversation: channel())]
        let after = [Conversation.channel(conversation: channel(unread: 2))]
        let calls = ConversationReadCalls(before: before, after: after, isOffline: isOffline)
        calls.messages = messages
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: ConversationReadService(calls: calls))
        model.allConversations = .done(response: before)
        return (model, calls)
    }

    private func unreadCounts(of model: MessagesAvailableViewModel) -> [Int?] {
        model.allConversations.value?.map { $0.baseConversation.unreadMessagesCount } ?? []
    }

    func testRequestPatchesTheMessageOfTheConversation() {
        let request = MessagesServiceImpl.MarkMessageAsUnreadRequest(courseId: 3, conversationId: 4, messageId: 5)

        XCTAssertEqual(request.method, .patch)
        XCTAssertEqual(request.resourceName, "api/communication/courses/3/conversations/4/messages/5/mark-as-unread")
    }

    func testAReadConversationWithMessagesCanBeMarkedAsUnread() {
        let (model, _) = makeModel(messages: .loading)

        XCTAssertTrue(model.canMarkAsUnread(channel()))
        XCTAssertTrue(model.canMarkAsUnread(channel(unread: 0)))
    }

    func testUnreadMutedArchivedAndEmptyConversationsCannotBeMarkedAsUnread() {
        let (model, _) = makeModel(messages: .loading)

        XCTAssertFalse(model.canMarkAsUnread(channel(unread: 3)), "already unread")
        XCTAssertFalse(model.canMarkAsUnread(channel(isMuted: true)), "muted conversations never show as unread")
        XCTAssertFalse(model.canMarkAsUnread(channel(isHidden: true)), "archived")
        XCTAssertFalse(model.canMarkAsUnread(channel(lastMessage: nil)), "no message to mark")
    }

    func testTheNewestMessageOfSomeoneElseIsMarkedAndTheListShowsItAsUnread() async throws {
        // Ascending on purpose, because the choice must not depend on the order of the answer.
        let messages = [
            message(id: 10, author: otherId, minute: 1),
            message(id: 11, author: otherId, minute: 3),
            message(id: 12, author: ownId, minute: 4)
        ]
        let (model, calls) = makeModel(messages: .done(response: messages))

        await model.markConversationAsUnread(conversationId: 7)

        XCTAssertEqual(calls.readConversations, [7], "The server only counts unread messages of a member, which the first read makes the user")
        XCTAssertEqual(calls.unreadMarks, [.init(courseId: courseId, conversationId: 7, messageId: 11)])
        XCTAssertEqual(unreadCounts(of: model), [2])
        let conversation = try XCTUnwrap(model.allConversations.value?.first?.baseConversation)
        XCTAssertTrue(ConversationListOrder.hasUnreadMessages(conversation))
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.showError)
    }

    func testOnlyMessagesOfTheUserLeaveNothingToMarkAndShowAMessage() async {
        let (model, calls) = makeModel(messages: .done(response: [message(id: 10, author: ownId, minute: 1)]))

        await model.markConversationAsUnread(conversationId: 7)

        XCTAssertEqual(calls.unreadMarks, [])
        XCTAssertEqual(model.error?.title, "There is no message from someone else that could be marked as unread.")
        XCTAssertEqual(unreadCounts(of: model), [0])
        XCTAssertFalse(model.isLoading)
    }

    func testFailingToLoadTheMessagesShowsTheErrorAndMarksNothing() async {
        let (model, calls) = makeModel(messages: .failure(error: UserFacingError(title: "No messages")))

        await model.markConversationAsUnread(conversationId: 7)

        XCTAssertEqual(calls.unreadMarks, [])
        XCTAssertEqual(model.error?.title, "No messages")
        XCTAssertFalse(model.isLoading)
    }

    func testAFailedRequestShowsTheErrorAndKeepsTheUnreadCounts() async {
        let (model, calls) = makeModel(messages: .done(response: [message(id: 10, author: otherId, minute: 1)]), isOffline: true)

        await model.markConversationAsUnread(conversationId: 7)

        XCTAssertEqual(calls.unreadMarks.count, 1)
        XCTAssertEqual(model.error?.title, "Offline")
        XCTAssertEqual(unreadCounts(of: model), [0])
        XCTAssertFalse(model.isLoading)
    }
}
