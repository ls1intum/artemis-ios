import XCTest
@testable import Messages

/// The reply button names the number of replies in the right plural form.
final class ReplyCountTests: XCTestCase {
    func testOneReplyIsSingular() {
        XCTAssertEqual(String(localized: .replyCount(1)), "1 reply")
    }

    func testSeveralRepliesArePlural() {
        XCTAssertEqual(String(localized: .replyCount(3)), "3 replies")
    }
}
