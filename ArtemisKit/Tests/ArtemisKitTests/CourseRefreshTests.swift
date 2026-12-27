import Common
import Observation
import SharedModels
import SharedServices
import os
import XCTest
@testable import CourseView

@MainActor
final class CourseRefreshTests: XCTestCase {
    private struct OfflineService: CourseService {
        private let error = UserFacingError(title: "offline")

        func getCourses() async -> DataState<CoursesForDashboardDTO> { .loading }
        func getCourse(courseId: Int) async -> DataState<CourseForOverviewDTO> { .loading }
        func getExerciseOverview(courseId: Int) async -> DataState<CourseExercisesForOverviewDTO> { .failure(error: error) }
        func getLectureOverview(courseId: Int) async -> DataState<[Lecture]> { .failure(error: error) }
        func getAvailableTabs(courseId: Int) async -> DataState<CourseAvailableTabsDTO> { .loading }
        func getCourseForAssessment(courseId: Int) async -> DataState<Course> { .loading }
        func getCourseMembers(courseId: Int, searchLoginOrName: String) async -> DataState<[UserNameAndLoginDTO]> { .loading }
    }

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

    func testALateAnswerDoesNotReplaceANewerOne() async throws {
        let service = HeldService()
        // The latest refresh asks for the precision first, because its exercises arrive first.
        let precisions = OSAllocatedUnfairLock(initialState: [2, 3])
        let model = try makeModel(courseService: service, reviewService: ReviewServiceFixture { _ in
            Data(#"{"id": 1, "accuracyOfScores": \#(precisions.withLock { $0.removeFirst() })}"#.utf8)
        })

        let formerExercises = Task { await model.refreshExercises() }
        let formerLectures = Task { await model.refreshLectures() }
        await waitUntil("The former requests run") { service.exercises.count == 1 && service.lectures.count == 1 }
        let latestExercises = Task { await model.refreshExercises() }
        let latestLectures = Task { await model.refreshLectures() }
        await waitUntil("The latest requests run") { service.exercises.count == 2 && service.lectures.count == 2 }
        service.exercises[1].resume(returning: try exercises("Latest"))
        service.lectures[1].resume(returning: .done(response: []))
        await latestExercises.value
        await latestLectures.value
        service.exercises[0].resume(returning: try exercises("Former"))
        service.lectures[0].resume(returning: .failure(error: UserFacingError(title: "offline")))
        await formerExercises.value
        await formerLectures.value

        XCTAssertEqual(model.exercisesOverview.value?.exercises?.map(\.baseExercise.title), ["Latest"])
        XCTAssertEqual(model.scorePrecision, 2)
        XCTAssertNotNil(model.lecturesOverview.value)
        XCTAssertFalse(model.showError)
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

    private func exercises(_ title: String) throws -> DataState<CourseExercisesForOverviewDTO> {
        let json = #"{"exercises": [{"type": "text", "id": 10, "title": "\#(title)", "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY"}]}"#
        return .done(response: try JSONDecoder().decode(CourseExercisesForOverviewDTO.self, from: Data(json.utf8)))
    }

    private func makeModel(courseService: CourseService = OfflineService(),
                           reviewService: ReviewService = ReviewServiceFixture()) throws -> CourseViewModel {
        let course = try JSONDecoder().decode(CourseForOverviewDTO.self, from: Data(#"{"id": 1, "title": "Course"}"#.utf8))
        return CourseViewModel(course: course, availableTabs: CourseAvailableTabsDTO(), courseService: courseService, reviewService: reviewService)
    }
}

/// Answers the refreshes only when the test says so.
@MainActor
@Observable
private final class HeldService: CourseService {
    private(set) var exercises: [CheckedContinuation<DataState<CourseExercisesForOverviewDTO>, Never>] = []
    private(set) var lectures: [CheckedContinuation<DataState<[Lecture]>, Never>] = []

    // A main actor method has to say so to witness an async requirement, or it counts as nonisolated.
    @MainActor
    func getExerciseOverview(courseId: Int) async -> DataState<CourseExercisesForOverviewDTO> {
        await withCheckedContinuation { exercises.append($0) }
    }
    @MainActor
    func getLectureOverview(courseId: Int) async -> DataState<[Lecture]> {
        await withCheckedContinuation { lectures.append($0) }
    }
    @MainActor
    func getCourses() async -> DataState<CoursesForDashboardDTO> { .loading }
    @MainActor
    func getCourse(courseId: Int) async -> DataState<CourseForOverviewDTO> { .loading }
    @MainActor
    func getAvailableTabs(courseId: Int) async -> DataState<CourseAvailableTabsDTO> { .loading }
    @MainActor
    func getCourseForAssessment(courseId: Int) async -> DataState<Course> { .loading }
    @MainActor
    func getCourseMembers(courseId: Int, searchLoginOrName: String) async -> DataState<[UserNameAndLoginDTO]> { .loading }
}
