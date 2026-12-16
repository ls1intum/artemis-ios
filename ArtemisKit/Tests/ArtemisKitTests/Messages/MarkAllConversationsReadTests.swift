import Common
import SharedModels
import XCTest
@testable import Messages

/// The course's conversation list marks all conversations as read with one action, which only makes sense while
/// something is unread and must neither run twice at once nor hide a failure.
@MainActor
final class MarkAllConversationsReadTests: XCTestCase {

    private func channel(id: Int64, unread: Int) -> Conversation {
        var channel = Channel.mock
        channel.id = id
        channel.unreadMessagesCount = unread
        return .channel(conversation: channel)
    }

    private func unreadCounts(of model: MessagesAvailableViewModel) -> [Int?] {
        model.allConversations.value?.map { $0.baseConversation.unreadMessagesCount }
            ?? []
    }

    private func makeModel(isOffline: Bool = false, unread: [Int] = [3, 0, 2]) -> (MessagesAvailableViewModel, ConversationReadCalls) {
        let before = unread.enumerated().map { channel(id: Int64($0.offset + 1), unread: $0.element) }
        let after = unread.indices.map { channel(id: Int64($0 + 1), unread: 0) }
        let calls = ConversationReadCalls(before: before, after: after, isOffline: isOffline)
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course,
                                               messagesService: ConversationReadService(calls: calls))
        model.allConversations = .done(response: before)
        return (model, calls)
    }

    func testUnreadConversationsAllowTheAction() {
        let (model, _) = makeModel(unread: [0, 4])

        XCTAssertTrue(model.hasUnreadConversations)
    }

    func testReadConversationsDoNotAllowTheAction() {
        let (model, _) = makeModel(unread: [0, 0])

        XCTAssertFalse(model.hasUnreadConversations)
    }

    func testTheActionIsNotAllowedWhileTheConversationsLoad() {
        let (model, _) = makeModel()
        model.allConversations = .loading

        XCTAssertFalse(model.hasUnreadConversations)
    }

    func testMarkingAllAsReadSendsTheCourseAndShowsNothingUnread() async {
        let (model, calls) = makeModel()

        await model.markAllConversationsAsRead()

        XCTAssertEqual(calls.markedCourses, [MessagesServiceStub.course.id])
        XCTAssertEqual(unreadCounts(of: model), [0, 0, 0])
        XCTAssertFalse(model.hasUnreadConversations)
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.showError)
    }

    func testAFailedRequestShowsTheErrorAndKeepsTheUnreadCounts() async {
        let (model, calls) = makeModel(isOffline: true)

        await model.markAllConversationsAsRead()

        XCTAssertEqual(calls.markedCourses, [MessagesServiceStub.course.id])
        XCTAssertEqual(model.error?.title, "Offline")
        XCTAssertTrue(model.showError)
        XCTAssertEqual(unreadCounts(of: model), [3, 0, 2])
        XCTAssertFalse(model.isLoading)
    }

    func testNothingIsSentWhenEverythingIsRead() async {
        let (model, calls) = makeModel(unread: [0, 0])

        await model.markAllConversationsAsRead()

        XCTAssertEqual(calls.markedCourses, [])
        XCTAssertFalse(model.isLoading)
    }

    func testASecondRequestWhileOneRunsIsIgnored() async {
        let (model, calls) = makeModel()
        let gate = NotificationMuteActionTests.Gate()
        calls.gate = gate

        let first = Task { await model.markAllConversationsAsRead() }
        // The request waits at the gate; yielding lets the first call reach it.
        for _ in 0..<100 where !gate.isHolding {
            await Task.yield()
        }
        XCTAssertTrue(gate.isHolding)
        XCTAssertTrue(model.isLoading)

        await model.markAllConversationsAsRead()
        gate.open()
        await first.value

        XCTAssertEqual(calls.markedCourses.count, 1)
        XCTAssertFalse(model.isLoading)
    }
}
