import RswiftResources
import XCTest
@testable import Messages

/// The reply button names the number of replies in the right plural form.
final class ReplyCountTests: XCTestCase {
    func testOneReplyIsSingular() {
        XCTAssertEqual(R.string.localizable.replyCount(1), "1 reply")
    }

    func testSeveralRepliesArePlural() {
        XCTAssertEqual(R.string.localizable.replyCount(3), "3 replies")
    }
}
