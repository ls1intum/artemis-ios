import XCTest
@testable import CourseRegistration

/// The strings of `CourseRegistration` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class CourseRegistrationStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .confirm), "Confirm")
    }
}
