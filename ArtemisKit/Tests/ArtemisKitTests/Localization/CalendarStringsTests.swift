import XCTest
@testable import Calendar

/// The strings of `Calendar` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class CalendarStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .configureDetail), "Long-press, then tap edit to configure.")
    }
}
