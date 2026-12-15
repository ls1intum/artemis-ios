import Common
import RswiftResources
import XCTest
@testable import CourseView

/// An exercise that nobody has started shows a dash instead of a score. The dash is not ASCII, so it was garbled
/// (`‚Äî`) while the strings formatted their arguments as C strings.
@MainActor
final class ExercisePointsTileTests: XCTestCase {
    func testExerciseWithoutResultShowsADashAsItsScore() {
        let model = ExerciseDetailViewModel(courseId: 1, exerciseId: 2, exercise: .loading)
        XCTAssertEqual(model.score, "—")
        XCTAssertEqual(R.string.localizable.points(model.score, "1"), "— / 1")
    }

    func testPointsKeepTheirDigits() {
        XCTAssertEqual(R.string.localizable.points("8.5", "10"), "8.5 / 10")
    }

    func testNonAsciiArgumentsAreKept() {
        XCTAssertEqual(R.string.localizable.assessment("Müller"), "Assessment: Müller")
        XCTAssertEqual(R.string.localizable.buildSuccessfulTests("–", "3"), "– of 3 passed")
    }
}
