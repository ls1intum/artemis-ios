import Common
import SharedModels
import UserStore
import XCTest
@testable import CourseView
@testable import Navigation

/// Courses, exercises and lectures share their title and web link once they are loaded.
@MainActor
final class CourseContentShareTests: XCTestCase {
    private func webLinks() throws -> ArtemisWebLinks {
        try XCTUnwrap(ArtemisWebLinks(session: UserSessionFactory.shared))
    }

    func testCourseSharesItsTitleAndLink() throws {
        let course = CourseForOverviewDTO.mock

        let model = CourseViewModel(course: course, availableTabs: CourseAvailableTabsDTO())

        XCTAssertEqual(model.webLink, SharedWebLink(title: course.title, url: try webLinks().course(id: course.id)))
    }

    func testExerciseSharesItsTitleAndLinkOnceLoaded() throws {
        let json = #"{"type": "text", "id": 12, "title": "Essay", "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY"}"#
        let model = ExerciseDetailViewModel(courseId: 3, exerciseId: 12, exercise: .loading)
        XCTAssertNil(model.webLink)

        model.exercise = .done(response: try JSONDecoder().decode(Exercise.self, from: Data(json.utf8)))

        XCTAssertEqual(model.webLink, SharedWebLink(title: "Essay", url: try webLinks().exercise(id: 12, courseId: 3)))
    }

    func testLectureSharesItsTitleAndLinkOnceLoaded() throws {
        let model = LectureDetailViewModel(course: .mock, lectureId: 7)
        XCTAssertNil(model.webLink)

        model.lecture = .done(response: try JSONDecoder().decode(Lecture.self, from: Data(#"{"id": 7, "title": "Intro"}"#.utf8)))

        XCTAssertEqual(model.webLink, SharedWebLink(title: "Intro", url: try webLinks().lecture(id: 7, courseId: CourseForOverviewDTO.mock.id)))
    }
}
