import XCTest
@testable import CourseView

/// The group headers of the exercise and lecture lists name the count in the right plural form.
final class CountStringsTests: XCTestCase {
    func testExerciseGroupCount() {
        XCTAssertEqual([0, 1, 2].map { String(localized: .exerciseGroupCount($0)) }, ["0 Exercises", "1 Exercise", "2 Exercises"])
    }

    func testLectureGroupCount() {
        XCTAssertEqual([0, 1, 2].map { String(localized: .lectureGroupCount($0)) }, ["0 Lectures", "1 Lecture", "2 Lectures"])
    }
}
