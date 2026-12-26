import XCTest
@testable import Messages

/// The reply button, the thread and the button that adds people name their number in the right plural form.
final class ReplyCountTests: XCTestCase {
    func testOneReplyIsSingular() {
        XCTAssertEqual(String(localized: .replyCount(1)), "1 reply")
    }

    func testSeveralRepliesArePlural() {
        XCTAssertEqual(String(localized: .replyCount(3)), "3 replies")
    }

    func testThreadReplyCount() {
        XCTAssertEqual([0, 1, 2].map { String(localized: .threadReplyCount($0)) }, ["0 Replies", "1 Reply", "2 Replies"])
    }

    func testAddSelectedUsers() {
        XCTAssertEqual([0, 1, 2].map { String(localized: .addSelectedUsers($0)) }, ["Add 0 users", "Add 1 user", "Add 2 users"])
    }
}
