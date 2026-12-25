import Common
import SharedModels
import SharedServices
import XCTest
@testable import CourseView

@MainActor
final class CourseRefreshTests: XCTestCase {
    private struct Service: CourseService {
        let exercises: @Sendable () -> DataState<CourseExercisesForOverviewDTO>
        let lectures: @Sendable () -> DataState<[Lecture]>

        func getCourses() async -> DataState<CoursesForDashboardDTO> { .loading }
        func getCourse(courseId: Int) async -> DataState<CourseForOverviewDTO> { .loading }
        func getExerciseOverview(courseId: Int) async -> DataState<CourseExercisesForOverviewDTO> { exercises() }
        func getLectureOverview(courseId: Int) async -> DataState<[Lecture]> { lectures() }
        func getAvailableTabs(courseId: Int) async -> DataState<CourseAvailableTabsDTO> { .loading }
        func getCourseForAssessment(courseId: Int) async -> DataState<Course> { .loading }
        func getCourseMembers(courseId: Int, searchLoginOrName: String) async -> DataState<[UserNameAndLoginDTO]> { .loading }
    }

    private static let offline = UserFacingError(title: "offline")

    func testFailedRefreshKeepsTheListsAndReportsTheError() async throws {
        let model = try makeModel()
        model.exercisesOverview = .done(response: try JSONDecoder().decode(CourseExercisesForOverviewDTO.self, from: Data("{}".utf8)))
        model.lecturesOverview = .done(response: [])

        await model.refreshExercises()
        XCTAssertNotNil(model.exercisesOverview.value)
        XCTAssertTrue(model.showError)

        model.showError = false
        await model.refreshLectures()
        XCTAssertNotNil(model.lecturesOverview.value)
        XCTAssertTrue(model.showError)
    }

    func testFailedFirstLoadShowsTheErrorState() async throws {
        let model = try makeModel()

        await model.refreshExercises()
        await model.refreshLectures()

        guard case .failure = model.exercisesOverview, case .failure = model.lecturesOverview else {
            XCTFail("The error states are missing")
            return
        }
        XCTAssertFalse(model.showError, "The error state already shows the error")
    }

    func testCancelledRefreshIsNotReported() async throws {
        let model = try makeModel()
        model.lecturesOverview = .done(response: [])

        let refresh = Task { await model.refreshLectures() }
        refresh.cancel()
        await refresh.value

        XCTAssertNotNil(model.lecturesOverview.value)
        XCTAssertFalse(model.showError)
    }

    private func makeModel() throws -> CourseViewModel {
        let course = try JSONDecoder().decode(CourseForOverviewDTO.self, from: Data(#"{"id": 1, "title": "Course"}"#.utf8))
        return CourseViewModel(course: course, availableTabs: CourseAvailableTabsDTO(),
                               courseService: Service(exercises: { .failure(error: Self.offline) }, lectures: { .failure(error: Self.offline) }))
    }
}
