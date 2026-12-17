import XCTest
@testable import ArtemisKit

/// The strings of `ArtemisKit` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class ArtemisKitStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .deeplinkNotSupported), "Link not supported by App")
    }

    func testStringWithArgumentsFillsThePlaceholders() {
        XCTAssertEqual(String(localized: .deeplinkOtherServerMessage("https://a.example", "https://b.example")), "This link belongs to https://a.example, but you are signed in to https://b.example.")
    }
}
