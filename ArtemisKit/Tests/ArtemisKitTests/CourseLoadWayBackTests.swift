import Common
import SharedModels
import SharedServices
import SwiftUI
import XCTest
@testable import Navigation

/// A course covers the courses. Until it is loaded, only the button of `CoursePathView` leads back to them.
@MainActor
final class CourseLoadWayBackTests: XCTestCase {
    private struct Service: CourseService {
        var course: DataState<CourseForOverviewDTO>
        var tabs: DataState<CourseAvailableTabsDTO>

        func getCourses() async -> DataState<CoursesForDashboardDTO> { .loading }
        func getCourse(courseId: Int) async -> DataState<CourseForOverviewDTO> { course }
        func getExerciseOverview(courseId: Int) async -> DataState<CourseExercisesForOverviewDTO> { .loading }
        func getLectureOverview(courseId: Int) async -> DataState<[Lecture]> { .loading }
        func getAvailableTabs(courseId: Int) async -> DataState<CourseAvailableTabsDTO> { tabs }
        func getCourseForAssessment(courseId: Int) async -> DataState<Course> { .loading }
        func getCourseMembers(courseId: Int, searchLoginOrName: String) async -> DataState<[UserNameAndLoginDTO]> { .loading }
    }

    private let refused = UserFacingError(title: "Refused")

    private func course() throws -> DataState<CourseForOverviewDTO> {
        .done(response: try JSONDecoder().decode(CourseForOverviewDTO.self, from: Data(#"{"id": 1, "title": "Course"}"#.utf8)))
    }

    private func isLoaded(course: DataState<CourseForOverviewDTO>, tabs: DataState<CourseAvailableTabsDTO>) async -> Bool {
        let model = CoursePathViewModel(path: CoursePath(id: 1), courseService: Service(course: course, tabs: tabs))
        XCTAssertFalse(model.isLoaded, "Nothing is loaded yet")
        await model.loadCourse()
        return model.isLoaded
    }

    func testCourseIsNotLoadedWhenOneOfTheRequestsFails() async throws {
        let withoutCourse = await isLoaded(course: .failure(error: refused), tabs: .done(response: CourseAvailableTabsDTO()))
        XCTAssertFalse(withoutCourse)

        let withoutTabs = await isLoaded(course: try course(), tabs: .failure(error: refused))
        XCTAssertFalse(withoutTabs)
    }

    func testCourseIsLoadedWithBothAnswers() async throws {
        let loaded = await isLoaded(course: try course(), tabs: .done(response: CourseAvailableTabsDTO()))
        XCTAssertTrue(loaded)
    }

    /// `CoursePathView` asks for the compact button, because the bar that replaces it on a wide iPad belongs to the course.
    func testCompactButtonIsVisibleOnEveryDevice() {
        XCTAssertTrue(BackToRootButton.isVisible(placement: .navBar, sizeClass: .compact, isPad: true))
        XCTAssertTrue(BackToRootButton.isVisible(placement: .navBar, sizeClass: .compact, isPad: false))
        XCTAssertFalse(BackToRootButton.isVisible(placement: .navBar, sizeClass: .regular, isPad: true))
        XCTAssertTrue(BackToRootButton.isVisible(placement: .tabBar, sizeClass: .regular, isPad: true))
    }

    func testButtonHasAName() {
        XCTAssertEqual(String(localized: .backToCourses), "Back to courses")
    }
}
