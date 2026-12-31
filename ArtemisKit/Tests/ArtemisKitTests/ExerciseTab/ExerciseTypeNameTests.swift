import SharedModels
import XCTest
@testable import CourseView

/// VoiceOver reads the name of the exercise type instead of the file name of its symbol.
final class ExerciseTypeNameTests: XCTestCase {
    func testKnownTypesHaveAName() throws {
        XCTAssertEqual(String(localized: try XCTUnwrap(Exercise.text(exercise: TextExercise(id: 1)).typeName)), "Text exercise")
        XCTAssertEqual(String(localized: try XCTUnwrap(Exercise.quiz(exercise: QuizExercise(id: 1)).typeName)), "Quiz")
    }
}
