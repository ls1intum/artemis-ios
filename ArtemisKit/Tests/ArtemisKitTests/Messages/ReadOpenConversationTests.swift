import Common
import SharedModels
import XCTest
@testable import Messages

/// A message that arrives in the conversation the user is reading counted as unread, on the server and in the list,
/// although the user saw it. Like the web client, the app now tells the server that the conversation is read.
@MainActor
final class ReadOpenConversationTests: XCTestCase {

    /// Which conversation the user is reading; the test changes it as the user would by opening and closing views.
    private final class Reading {
        var conversationIds: Set<Int64> = []
    }

    private let newMessageDate = Date(timeIntervalSince1970: 1_704_710_000)

    private func channel(id: Int64 = 7, unread: Int = 0, isMuted: Bool = false) -> Channel {
        var channel = Channel(id: id)
        channel.unreadMessagesCount = unread
        channel.isMuted = isMuted
        return channel
    }

    /// `server` is what the server answers when the list is loaded again, by default the same as the list.
    private func makeModel(with channel: Channel,
                           server: Channel? = nil) -> (MessagesAvailableViewModel, ConversationReadCalls, Reading) {
        let conversations: [Conversation] = [.channel(conversation: channel)]
        let loaded: [Conversation] = [.channel(conversation: server ?? channel)]
        let calls = ConversationReadCalls(before: loaded, after: loaded)
        let reading = Reading()
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course,
                                               messagesService: ConversationReadService(calls: calls),
                                               isReading: { reading.conversationIds.contains($0) })
        model.allConversations = .done(response: conversations)
        return (model, calls, reading)
    }

    private func newMessage(in channel: Channel) -> Conversation {
        var channel = channel
        channel.lastMessageDate = newMessageDate
        return .channel(conversation: channel)
    }

    private func unreadCount(_ model: MessagesAvailableViewModel) -> Int? {
        model.allConversations.value?.first?.baseConversation.unreadMessagesCount
    }

    /// The gate is no observable state, so the test hands the main actor to the held request until it has arrived.
    private func waitUntilHolding(_ gate: NotificationMuteActionTests.Gate, _ description: String) async {
        for _ in 0..<1000 where !gate.isHolding {
            await Task.yield()
        }
        XCTAssertTrue(gate.isHolding, description)
    }

    // MARK: A message arrives

    func testAMessageInTheConversationBeingReadIsMarkedAsRead() async {
        let open = channel(unread: 1)
        let (model, calls, reading) = makeModel(with: open)
        reading.conversationIds = [open.id]

        model.handleNewMessage(conversationWithNewMessage: newMessage(in: open))
        await waitUntil("the conversation is read") { self.unreadCount(model) == 0 }

        XCTAssertEqual(calls.readConversations, [open.id])
        XCTAssertEqual(model.allConversations.value?.first?.baseConversation.lastMessageDate, newMessageDate)
    }

    func testAMessageInAnotherConversationIsCountedAsUnread() {
        let other = channel()
        let (model, calls, reading) = makeModel(with: other)
        reading.conversationIds = [other.id + 1]

        model.handleNewMessage(conversationWithNewMessage: newMessage(in: other))

        XCTAssertEqual(unreadCount(model), 1)
        XCTAssertEqual(calls.readConversations, [])
    }

    func testAMessageInAMutedConversationBeingReadChangesNothing() {
        let muted = channel(isMuted: true)
        let (model, calls, reading) = makeModel(with: muted)
        reading.conversationIds = [muted.id]

        model.handleNewMessage(conversationWithNewMessage: newMessage(in: muted))

        XCTAssertEqual(unreadCount(model), 0)
        XCTAssertEqual(calls.readConversations, [], "The server does not count messages of muted conversations")
    }

    // MARK: The server answers

    func testAFailedReadKeepsTheCount() async {
        let open = channel(unread: 1)
        let (model, calls, _) = makeModel(with: open)
        calls.readAnswers = [(gate: nil, result: .failure(error: UserFacingError(title: "Offline")))]

        await model.readConversation(id: open.id)

        XCTAssertEqual(calls.readConversations, [open.id])
        XCTAssertEqual(unreadCount(model), 1, "The server still counts the message, so the list must not hide it")
    }

    func testAFailedReadOfAnArrivedMessageShowsTheCountOfTheServer() async {
        let open = channel()
        let (model, calls, reading) = makeModel(with: open, server: channel(unread: 1))
        calls.readAnswers = [(gate: nil, result: .failure(error: UserFacingError(title: "Offline")))]
        reading.conversationIds = [open.id]

        model.handleNewMessage(conversationWithNewMessage: newMessage(in: open))

        await waitUntil("the list shows the message the server still counts") { self.unreadCount(model) == 1 }
    }

    func testTheCountOfAFailedReadDoesNotReplaceALaterSuccessfulRead() async {
        let open = channel()
        let (model, calls, reading) = makeModel(with: open, server: channel(unread: 1))
        let listGate = NotificationMuteActionTests.Gate()
        calls.listGate = listGate
        calls.readAnswers = [(gate: nil, result: .failure(error: UserFacingError(title: "Offline"))),
                             (gate: nil, result: .success)]
        reading.conversationIds = [open.id]
        model.handleNewMessage(conversationWithNewMessage: newMessage(in: open))
        await waitUntilHolding(listGate, "the failed read asks the server for its count")

        // Another message arrives, and this time the server is reached.
        model.handleNewMessage(conversationWithNewMessage: newMessage(in: open))
        await waitUntil("the second read is sent") { calls.readConversations.count == 2 }
        for _ in 0..<100 {
            await Task.yield()
        }
        listGate.open()
        for _ in 0..<100 {
            await Task.yield()
        }

        XCTAssertEqual(unreadCount(model), 0, "The count from before the successful read is outdated")
    }

    func testAMessageArrivingUnseenBeforeTheReadIsSentKeepsItsCount() async {
        let open = channel()
        let (model, calls, reading) = makeModel(with: open)
        reading.conversationIds = [open.id]
        model.handleNewMessage(conversationWithNewMessage: newMessage(in: open))

        // The user leaves before the read is sent, and another message arrives.
        reading.conversationIds = []
        model.handleNewMessage(conversationWithNewMessage: newMessage(in: open))
        for _ in 0..<100 {
            await Task.yield()
        }

        XCTAssertEqual(calls.readConversations, [], "The read was replaced before it was sent")
        XCTAssertEqual(unreadCount(model), 1)
    }

    func testAReadThatSucceedsAfterAnUnseenMessageKeepsThatMessageUnread() async {
        let open = channel()
        let (model, calls, reading) = makeModel(with: open)
        let gate = NotificationMuteActionTests.Gate()
        calls.readAnswers = [(gate: gate, result: .success)]
        reading.conversationIds = [open.id]
        let read = Task { await model.readConversation(id: open.id) }
        await waitUntilHolding(gate, "the read waits for the server")

        // The user leaves the conversation, and a message arrives before the server has answered.
        reading.conversationIds = []
        model.handleNewMessage(conversationWithNewMessage: newMessage(in: open))
        gate.open()
        await read.value

        XCTAssertEqual(unreadCount(model), 1, "The server marked the conversation read before this message arrived")
    }

    // MARK: The user sees the conversation again

    func testMessagesThatArrivedUnseenAreReadWhenTheConversationIsSeenAgain() async {
        let open = channel()
        let (model, calls, reading) = makeModel(with: open)
        model.handleNewMessage(conversationWithNewMessage: newMessage(in: open))
        XCTAssertEqual(unreadCount(model), 1)

        reading.conversationIds = [open.id]
        await model.readVisibleConversations()

        XCTAssertEqual(calls.readConversations, [open.id])
        XCTAssertEqual(unreadCount(model), 0)
    }

    func testSeeingAConversationWithoutUnreadMessagesSendsNothing() async {
        let open = channel()
        let (model, calls, reading) = makeModel(with: open)
        reading.conversationIds = [open.id]

        await model.readVisibleConversations()

        XCTAssertEqual(calls.readConversations, [])
    }
}
