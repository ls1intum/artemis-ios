import XCTest
@testable import CourseView

/// The strings of `CourseView` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class CourseViewStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .aboutVideo), "About video")
    }

    func testStringWithArgumentsFillsThePlaceholders() {
        XCTAssertEqual(String(localized: .buildSuccessfulTests("3", "4")), "3 of 4 passed")
    }
}
