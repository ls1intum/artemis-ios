import SharedModels
import XCTest
@testable import Messages

/// The New chip sits in a message's header, and a message that continues its author's group has no header. New messages
/// that continued a group the user had already read were therefore not marked as new.
final class UnreadGroupBoundaryTests: XCTestCase {

    private let otherId: Int64 = 2
    private let ownId: Int64 = 1
    private let lastReadDate = Date(timeIntervalSince1970: 1_704_706_892 + 2 * 60)

    private func message(id: Int64, author: Int64, minute: Int) -> Message {
        var message = Message(id: id)
        message.author = ConversationUser(id: author)
        message.creationDate = Date(timeIntervalSince1970: 1_704_706_892 + Double(minute) * 60)
        return message
    }

    func testFirstUnreadMessageStartsAGroupOfItsOwn() {
        let read = message(id: 1, author: otherId, minute: 1)
        let unread = message(id: 2, author: otherId, minute: 3)

        XCTAssertTrue(unread.isContinuation(of: read))
        XCTAssertFalse(unread.isContinuation(of: read, lastReadDate: lastReadDate, userId: ownId))
    }

    func testUnreadMessagesStillGroupWithEachOther() {
        let first = message(id: 1, author: otherId, minute: 3)
        let second = message(id: 2, author: otherId, minute: 4)

        XCTAssertTrue(second.isContinuation(of: first, lastReadDate: lastReadDate, userId: ownId))
    }

    func testReadMessagesStillGroupWithEachOther() {
        let first = message(id: 1, author: otherId, minute: 0)
        let second = message(id: 2, author: otherId, minute: 1)

        XCTAssertTrue(second.isContinuation(of: first, lastReadDate: lastReadDate, userId: ownId))
    }

    func testOwnMessagesAreNeverNewAndStayGrouped() {
        let read = message(id: 1, author: ownId, minute: 1)
        let sent = message(id: 2, author: ownId, minute: 3)

        XCTAssertTrue(sent.isContinuation(of: read, lastReadDate: lastReadDate, userId: ownId))
    }

    func testWithoutReadDateGroupingIsUnchanged() {
        let first = message(id: 1, author: otherId, minute: 1)
        let second = message(id: 2, author: otherId, minute: 3)

        XCTAssertTrue(second.isContinuation(of: first, lastReadDate: nil, userId: ownId))
    }
}
