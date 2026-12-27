import SharedModels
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
