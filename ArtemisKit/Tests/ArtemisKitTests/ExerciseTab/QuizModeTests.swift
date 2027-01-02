import SharedModels
import XCTest
@testable import CourseView

/// The details of a quiz name its mode in the language of the app instead of showing the value of the server.
final class QuizModeTests: XCTestCase {
    func testKnownModesHaveAName() throws {
        XCTAssertEqual(String(localized: try XCTUnwrap(QuizMode.synchronized.name)), "All at once")
        XCTAssertEqual(String(localized: try XCTUnwrap(QuizMode.batched.name)), "In batches")
        XCTAssertEqual(String(localized: try XCTUnwrap(QuizMode.individual.name)), "Individually")
        XCTAssertNil(QuizMode.unknown.name)
    }
}
