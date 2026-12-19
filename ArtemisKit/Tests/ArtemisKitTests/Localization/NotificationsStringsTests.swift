import XCTest
@testable import Notifications

/// The strings of `Notifications` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class NotificationsStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .artemisLabel), "Artemis")
    }

    func testStringWithArgumentsFillsThePlaceholders() {
        XCTAssertEqual(String(localized: .notificationAuthorLabel("Message", "Ada")), "Message by Ada")
    }
}
