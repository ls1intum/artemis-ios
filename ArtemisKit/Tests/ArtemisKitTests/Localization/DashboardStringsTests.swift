import XCTest
@testable import Dashboard

/// The strings of `Dashboard` come from its own String Catalog through the generated symbols. A symbol that does not find its
/// table or bundle would return the key instead of the English text.
final class DashboardStringsTests: XCTestCase {
    func testStringComesFromTheModuleCatalog() {
        XCTAssertEqual(String(localized: .dashboardNextExerciseLabel), "Next Exercise")
    }

    func testStringWithArgumentsFillsThePlaceholders() {
        XCTAssertEqual(String(localized: .dashboardScoreLabel("5", "10")), "5 / 10 Points")
    }
}
