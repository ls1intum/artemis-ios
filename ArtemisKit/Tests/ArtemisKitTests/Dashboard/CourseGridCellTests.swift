import Navigation
import SharedModels
import SwiftUI
import XCTest
@testable import Dashboard

/// The dashboard shows the points of a course as soon as there are points to reach.
@MainActor
final class CourseGridCellTests: XCTestCase {
    private func cell(achieved: Double, reachable: Double) -> CourseGridCell {
        var course = CourseServiceStub.course
        course.totalScores?.studentScores.absoluteScore = achieved
        course.totalScores?.reachablePoints = reachable
        return CourseGridCell(courseForDashboard: course, viewModel: DashboardViewModel(courseService: CourseServiceStub()))
    }

    private func height(titleWords: Int, exerciseWords: Int = 1) -> CGFloat {
        func title(_ words: Int) -> String {
            Array(repeating: "Lorem", count: words).joined(separator: " ")
        }
        var exercise = TextExercise(id: 1)
        exercise.title = title(exerciseWords)
        exercise.dueDate = .distantFuture
        var course = CourseServiceStub.course
        course.course.title = title(titleWords)
        course.course.exercises = [.text(exercise: exercise)]
        let cell = CourseGridCell(courseForDashboard: course, viewModel: DashboardViewModel(courseService: CourseServiceStub()))
            .environment(NavigationController())
        return UIHostingController(rootView: cell).sizeThatFits(in: CGSize(width: 390, height: CGFloat.infinity)).height
    }

    func testTheCourseTitleIsNeverCutOff() {
        XCTAssertGreaterThan(height(titleWords: 40), height(titleWords: 20))
    }

    func testTheNextExerciseIsNeverCutOff() {
        XCTAssertGreaterThan(height(titleWords: 1, exerciseWords: 20), height(titleWords: 1, exerciseWords: 1))
    }

    func testAStudentWithoutPointsHasStatistics() throws {
        let statistics = try XCTUnwrap(cell(achieved: 0, reachable: 35).statistics)

        XCTAssertEqual(statistics.studentScores.absoluteScore, 0)
        XCTAssertEqual(statistics.reachablePoints, 35)
    }

    func testACourseWithoutReachablePointsHasNoStatistics() {
        XCTAssertNil(cell(achieved: 0, reachable: 0).statistics)
    }

    func testACourseWithoutScoresHasNoStatistics() {
        var course = CourseServiceStub.course
        course.totalScores = nil

        XCTAssertNil(CourseGridCell(courseForDashboard: course, viewModel: DashboardViewModel(courseService: CourseServiceStub())).statistics)
    }
}
