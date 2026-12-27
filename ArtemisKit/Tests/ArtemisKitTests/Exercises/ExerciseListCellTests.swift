import Navigation
import SharedModels
import SwiftUI
import XCTest
@testable import CourseView

/// The title of an exercise wraps in the list instead of being cut off after the first line.
@MainActor
final class ExerciseListCellTests: XCTestCase {
    private func height(titleWords: Int, dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        var exercise = TextExercise(id: 1)
        exercise.title = Array(repeating: "Lorem", count: titleWords).joined(separator: " ")
        let cell = ExerciseListCell(course: .mock, exercise: .text(exercise: exercise))
            .environment(NavigationController())
            .dynamicTypeSize(dynamicTypeSize)
        return UIHostingController(rootView: cell).sizeThatFits(in: CGSize(width: 360, height: CGFloat.infinity)).height
    }

    func testLongTitleUsesASecondLine() {
        XCTAssertGreaterThan(height(titleWords: 8, dynamicTypeSize: .large), height(titleWords: 1, dynamicTypeSize: .large))
        XCTAssertEqual(height(titleWords: 80, dynamicTypeSize: .large), height(titleWords: 8, dynamicTypeSize: .large))
    }

    func testTitleIsNeverCutOffAtAccessibilitySizes() {
        XCTAssertGreaterThan(height(titleWords: 12, dynamicTypeSize: .accessibility5), height(titleWords: 4, dynamicTypeSize: .accessibility5))
    }
}
