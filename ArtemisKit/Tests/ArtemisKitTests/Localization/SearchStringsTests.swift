import XCTest
@testable import Search

/// The strings of `Search` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class SearchStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .askIris), "Ask Iris")
    }
}
