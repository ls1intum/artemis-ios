import Common
import SharedModels
import SharedServices
import XCTest
@testable import Navigation

@MainActor
final class CoursePathViewModelTests: XCTestCase {
    /// The presentation of the course can cancel the task of the view although the course stays, and SwiftUI does not
    /// start the task again.
    func testCourseIsShownAlthoughTheTaskOfTheViewIsCancelled() async throws {
        let service = HeldCourseService()
        let model = CoursePathViewModel(path: CoursePath(id: 1), courseService: service)
        let taskOfView = Task { await model.loadCourse() }
        for _ in 0..<100 where service.held == nil { await Task.yield() }
        let held = try XCTUnwrap(service.held)
        taskOfView.cancel()
        held.resume()
        await taskOfView.value
        XCTAssertEqual(model.course.value?.id, 1)
        XCTAssertNotNil(model.tabs.value)
    }

    func testViewThatAppearsAgainWaitsForTheRunningLoad() async throws {
        let service = HeldCourseService()
        let model = CoursePathViewModel(path: CoursePath(id: 1), courseService: service)
        let first = Task { await model.loadCourse() }
        for _ in 0..<100 where service.held == nil { await Task.yield() }
        let held = try XCTUnwrap(service.held)
        first.cancel()
        let second = Task { await model.loadCourse() }
        for _ in 0..<100 { await Task.yield() }
        held.resume()
        await first.value
        await second.value
        XCTAssertEqual(service.loads, 1)
        XCTAssertEqual(model.course.value?.id, 1)
    }

    func testCourseIsLoadedAgainAfterAFailure() async {
        let service = HeldCourseService()
        service.holds = false
        service.fails = true
        let model = CoursePathViewModel(path: CoursePath(id: 1), courseService: service)
        await model.loadCourse()
        XCTAssertNil(model.course.value)
        service.fails = false
        await model.loadCourse()
        XCTAssertEqual(model.course.value?.id, 1)
    }
}

/// Holds the first request for the course until the test resumes it. A cancelled request fails, as with `URLSession`.
@MainActor
private final class HeldCourseService: CourseService {
    var holds = true
    var fails = false
    var loads = 0
    var held: CheckedContinuation<Void, Never>?

    private let unused = UserFacingError(title: "unused")

    // A main actor method has to say so to witness an async requirement, or it counts as nonisolated.
    @MainActor
    func getCourse(courseId: Int) async -> DataState<CourseForOverviewDTO> {
        loads += 1
        if holds, loads == 1 {
            await withCheckedContinuation { held = $0 }
        }
        if Task.isCancelled || fails {
            return .failure(error: UserFacingError(title: "Cancelled"))
        }
        let course = Course(id: courseId, courseInformationSharingConfiguration: .communicationAndMessaging)
        return .done(response: CourseForOverviewDTO(course: course))
    }

    @MainActor
    func getAvailableTabs(courseId: Int) async -> DataState<CourseAvailableTabsDTO> {
        .done(response: CourseAvailableTabsDTO())
    }

    @MainActor
    func getCourses() async -> DataState<CoursesForDashboardDTO> {
        .failure(error: unused)
    }

    @MainActor
    func getExerciseOverview(courseId: Int) async -> DataState<CourseExercisesForOverviewDTO> {
        .failure(error: unused)
    }

    @MainActor
    func getLectureOverview(courseId: Int) async -> DataState<[Lecture]> {
        .failure(error: unused)
    }

    @MainActor
    func getCourseForAssessment(courseId: Int) async -> DataState<Course> {
        .failure(error: unused)
    }

    @MainActor
    func getCourseMembers(courseId: Int, searchLoginOrName: String) async -> DataState<[UserNameAndLoginDTO]> {
        .failure(error: unused)
    }
}
