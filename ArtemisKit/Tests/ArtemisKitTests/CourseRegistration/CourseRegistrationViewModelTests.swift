import Common
import SharedModels
import XCTest
@testable import CourseRegistration

/// The list of the courses to enroll in is ordered, complete, and stays when a request fails.
@MainActor
final class CourseRegistrationViewModelTests: XCTestCase {
    /// Keeps every request for the courses open until the test answers it.
    @MainActor
    private final class Server: CourseRegistrationService {
        var enrollment: NetworkResponse = .success
        private var requests: [CheckedContinuation<DataState<[CourseForEnrollmentDTO]>, Never>?] = []
        private var arrival: XCTestExpectation?

        func expectRequest(_ expectation: XCTestExpectation) {
            arrival = expectation
        }

        func answer(_ request: Int, with result: DataState<[CourseForEnrollmentDTO]>) {
            requests[request]?.resume(returning: result)
            requests[request] = nil
        }

        @MainActor
        func fetchRegistrableCourses() async -> DataState<[CourseForEnrollmentDTO]> {
            await withCheckedContinuation { continuation in
                requests.append(continuation)
                arrival?.fulfill()
            }
        }

        @MainActor
        func registerInCourse(courseId: Int) async -> NetworkResponse {
            enrollment
        }
    }

    private let server = Server()
    private let failure = DataState<[CourseForEnrollmentDTO]>.failure(error: UserFacingError(title: "Offline"))
    private var didEnroll = false
    private lazy var model = CourseRegistrationViewModel(successCompletion: { [weak self] in self?.didEnroll = true }, courseRegistrationService: server)

    private func courses(_ json: String) throws -> [CourseForEnrollmentDTO] {
        try JSONDecoder().decode([CourseForEnrollmentDTO].self, from: Data(json.utf8))
    }

    private var shownCourses: [Int]? {
        model.registrableCourses.value?.flatMap(\.courses).map(\.id)
    }

    /// Starts a load and returns once its request waits for the answer.
    private func startLoad() async -> Task<Void, Never> {
        let arrived = expectation(description: "request arrived")
        server.expectRequest(arrived)
        let load = Task { await model.loadCourses() }
        await fulfillment(of: [arrived], timeout: 5)
        return load
    }

    private func load(_ request: Int, _ result: DataState<[CourseForEnrollmentDTO]>) async {
        let load = await startLoad()
        server.answer(request, with: result)
        await load.value
    }

    func testNewestSemesterComesFirstAndCoursesWithoutASemesterLast() throws {
        let semesters = ["SS24", nil, "WS24/25", "Archive 10", "WS25/26", " ", "SS25", "Archive 2", "WS23/24", ""]
        let json = semesters.enumerated().map { index, semester in
            #"{"id": \#(index), "title": "Course"\#(semester.map { #", "semester": "\#($0)""# } ?? "")}"#
        }
        let groups = SemesterCourses.grouping(try courses("[\(json.joined(separator: ","))]"))

        XCTAssertEqual(groups.map(\.title),
                       ["WS25/26", "SS25", "WS24/25", "SS24", "WS23/24", "Archive 2", "Archive 10", "Without semester"])
        XCTAssertEqual(groups.last?.courses.count, 3)
    }

    func testCoursesOfASemesterAreSortedAndNoneIsLeftOut() throws {
        let groups = SemesterCourses.grouping(try courses("""
        [{"id": 1, "title": "beta", "semester": "SS25"}, {"id": 2, "title": "Alpha 10", "semester": "SS25"},
         {"id": 3, "semester": "SS25"}, {"id": 4, "title": "Alpha 2", "semester": "SS25"}]
        """))

        XCTAssertEqual(groups.flatMap(\.courses).map(\.displayTitle), ["Alpha 2", "Alpha 10", "beta", "Course without title"])
    }

    func testBlankConfirmationMessageCountsAsNone() throws {
        let messages = try courses(#"""
        [{"id": 1}, {"id": 2, "enrollmentConfirmationMessage": " \n"}, {"id": 3, "enrollmentConfirmationMessage": "**Really?**"}]
        """#).map(\.confirmationMessage)

        XCTAssertEqual(messages, [nil, nil, "**Really?**"])
    }

    /// Four spaces before every line would show the Markdown of the whole description as code.
    func testIndentationOfTheWholeDescriptionIsRemoved() throws {
        let descriptions = try courses(#"""
        [{"id": 1},
         {"id": 2, "description": " \n"},
         {"id": 3, "description": "    # Title\n\n    - One\n      - Two\n  \n    **End**"},
         {"id": 4, "description": "Text\n\n    code"}]
        """#).map(\.shownDescription)

        XCTAssertEqual(descriptions, [nil, nil, "# Title\n\n- One\n  - Two\n\n**End**", "Text\n\n    code"])
    }

    func testOnlyPrerequisitesWithATextAreListed() throws {
        let listed = try courses("""
        [{"id": 1}, {"id": 2, "prerequisites": [
            {"id": 7, "title": "Recursion", "masteryThreshold": 80, "optional": false},
            {"id": 8, "title": " ", "masteryThreshold": 80, "optional": false},
            {"id": 9, "description": "Write tests", "masteryThreshold": 80, "optional": true}]}]
        """).map { $0.listedPrerequisites.map(\.id) }

        XCTAssertEqual(listed, [[], [7, 9]])
    }

    func testRejectedEnrollmentKeepsTheList() async throws {
        let course = try courses(#"[{"id": 1, "title": "Course"}]"#)
        await load(0, .done(response: course))
        server.enrollment = .failure(error: UserFacingError(title: "Rejected"))

        await model.signUpForCourse(course[0])

        XCTAssertEqual(shownCourses, [1])
        XCTAssertTrue(model.showError)
        XCTAssertEqual(model.error?.title, "Rejected")
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(didEnroll)
    }

    func testAcceptedEnrollmentIsReported() async throws {
        await model.signUpForCourse(try courses(#"[{"id": 1}]"#)[0])

        XCTAssertTrue(didEnroll)
        XCTAssertFalse(model.showError)
        XCTAssertFalse(model.isLoading)
    }

    func testOnlyTheFirstFailureReplacesTheList() async throws {
        await load(0, failure)
        guard case .failure = model.registrableCourses else {
            XCTFail("Got \(model.registrableCourses)")
            return
        }
        XCTAssertFalse(model.showError)

        await load(1, .done(response: try courses(#"[{"id": 1}]"#)))
        await load(2, failure)

        XCTAssertEqual(shownCourses, [1])
        XCTAssertTrue(model.showError)
    }

    func testLateAnswerDoesNotReplaceANewerOne() async throws {
        let old = await startLoad()
        let new = await startLoad()
        server.answer(1, with: .done(response: try courses(#"[{"id": 2}]"#)))
        await new.value
        server.answer(0, with: .done(response: try courses(#"[{"id": 1}]"#)))
        await old.value

        XCTAssertEqual(shownCourses, [2])
    }

    func testOlderAnswerIsShownWhenTheNewerLoadWasCancelled() async throws {
        let old = await startLoad()
        let cancelled = await startLoad()
        cancelled.cancel()
        server.answer(1, with: failure)
        await cancelled.value
        server.answer(0, with: .done(response: try courses(#"[{"id": 1}]"#)))
        await old.value

        XCTAssertEqual(shownCourses, [1])
        XCTAssertFalse(model.showError)
    }
}
