import Common
import SharedModels
import SwiftUI
import UserStore
import XCTest
@testable import CourseView
@testable import Navigation

/// An exercise unit of a lecture links to an `ExercisePath`, which the detail column of the lecture tab has to open.
@MainActor
final class LectureExerciseNavigationTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        _ = try XCTUnwrap(UserSessionFactory.shared.institution?.baseURL?.host(), "The tests need the host of a server")
        RecordingURLProtocol.reset()
        URLProtocol.registerClass(RecordingURLProtocol.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(RecordingURLProtocol.self)
        RecordingURLProtocol.reset()
        try await super.tearDown()
    }

    func testExerciseOfALectureOpensOnTopOfTheLecture() async throws {
        let course = CourseForOverviewDTO(course: Course(id: 1, courseInformationSharingConfiguration: .disabled))
        let coursePath = CoursePath(id: 1)
        let navigation = NavigationController()
        navigation.selectedPath = LecturePath(id: 2, coursePath: coursePath)
        let model = CourseViewModel(course: course, availableTabs: .init())
        let host = UIHostingController(rootView: LectureDetailColumn(viewModel: model).environment(navigation))
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await waitForRequest(of: "/lectures/2/")

        navigation.tabPath.append(ExercisePath(id: 10, coursePath: coursePath))

        // Only the page of the exercise asks for the exercise, so the request shows that the page opened.
        try await waitForRequest(of: "/exercises/10/")
        XCTAssertEqual((navigation.selectedPath as? LecturePath)?.id, 2, "Back has to return to the lecture")
        XCTAssertEqual(navigation.tabPath.count, 1)
    }

    private func waitForRequest(of resource: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<500 {
            if RecordingURLProtocol.requests.contains(where: { $0.absoluteString.contains(resource) }) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Nothing requested \(resource)", file: file, line: line)
    }
}
