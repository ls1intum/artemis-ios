import XCTest
@testable import Navigation

/// The strings of `Navigation` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class NavigationStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .linkCannotBeOpened), "This link cannot be opened.")
    }
}
