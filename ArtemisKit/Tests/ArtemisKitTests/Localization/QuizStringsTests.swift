import XCTest
@testable import Quiz

/// The strings of `Quiz` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class QuizStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .aboutTraining), "How Training Works")
    }

    func testStringWithArgumentsFillsThePlaceholders() {
        XCTAssertEqual(String(localized: .leaguePoints("3", "5")), "3 / 5 points")
    }
}
