import XCTest
@testable import Iris

/// The strings of `Iris` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class IrisStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .aboutIris), "About Iris")
    }

    func testStringWithArgumentsFillsThePlaceholders() {
        XCTAssertEqual(String(localized: .contextAdded("Lecture 1")), "Added Lecture 1")
    }
}
