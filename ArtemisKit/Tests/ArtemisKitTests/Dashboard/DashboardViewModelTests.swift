import Common
import SharedModels
import SharedServices
import XCTest
@testable import Dashboard

/// The dashboard keeps the loaded courses when a refresh fails, and shows them in an order the user expects.
@MainActor
final class DashboardViewModelTests: XCTestCase {
    /// Keeps every request open until the test answers it.
    @MainActor
    private final class Server: CourseService {
        private var requests: [CheckedContinuation<DataState<CoursesForDashboardDTO>, Never>?] = []
        private var arrival: XCTestExpectation?

        func expectRequest(_ expectation: XCTestExpectation) {
            arrival = expectation
        }

        func answer(_ request: Int, with result: DataState<CoursesForDashboardDTO>) {
            requests[request]?.resume(returning: result)
            requests[request] = nil
        }

        @MainActor
        func getCourses() async -> DataState<CoursesForDashboardDTO> {
            await withCheckedContinuation { continuation in
                requests.append(continuation)
                arrival?.fulfill()
            }
        }

        func getCourse(courseId: Int) async -> DataState<CourseForOverviewDTO> { .loading }
        func getExerciseOverview(courseId: Int) async -> DataState<CourseExercisesForOverviewDTO> { .loading }
        func getLectureOverview(courseId: Int) async -> DataState<[Lecture]> { .loading }
        func getAvailableTabs(courseId: Int) async -> DataState<CourseAvailableTabsDTO> { .loading }
        func getCourseForAssessment(courseId: Int) async -> DataState<Course> { .loading }
        func getCourseMembers(courseId: Int, searchLoginOrName: String) async -> DataState<[UserNameAndLoginDTO]> { .loading }
    }

    private static let recentsKey = "recentCourseIds"

    private let server = Server()
    private let failure = DataState<CoursesForDashboardDTO>.failure(error: UserFacingError(title: "Offline"))
    private var sessionID = UUID()
    private var isCovered = false
    private var savedRecents: Any?
    private lazy var model = DashboardViewModel(courseService: server, sessionID: { [weak self] in self?.sessionID })

    override func setUp() async throws {
        try await super.setUp()
        savedRecents = UserDefaults.standard.object(forKey: Self.recentsKey)
        UserDefaults.standard.removeObject(forKey: Self.recentsKey)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedRecents, forKey: Self.recentsKey)
        try await super.tearDown()
    }

    private func courses(_ titles: String?...) -> DataState<CoursesForDashboardDTO> {
        let courses = titles.enumerated().map { index, title in
            var course = Course(id: index + 1, courseInformationSharingConfiguration: .disabled)
            course.title = title
            return CourseForDashboardDTO(course: course)
        }
        var response = CoursesForDashboardDTO.mock
        response.courses = courses
        return .done(response: response)
    }

    func testCoursesAreSortedInBothDirections() {
        model.coursesForDashboard = courses("Algorithms", "Biology", "Chemistry")
        XCTAssertEqual(model.otherCourses.map(\.course.title), ["Algorithms", "Biology", "Chemistry"])

        model.sortOrder = .reverse

        XCTAssertEqual(model.otherCourses.map(\.course.title), ["Chemistry", "Biology", "Algorithms"])
        model.searchText = "o"
        XCTAssertEqual(model.otherCourses.map(\.course.title), ["Biology", "Algorithms"])
    }

    private var shownTitles: [String?]? {
        model.coursesForDashboard.value?.courses?.map(\.course.title)
    }

    /// Starts a load and returns once its request waits for the answer.
    private func startLoad() async -> Task<Void, Never> {
        let arrived = expectation(description: "request arrived")
        server.expectRequest(arrived)
        let load = Task { await model.loadCourses(isCovered: { isCovered }) }
        await fulfillment(of: [arrived], timeout: 5)
        return load
    }

    private func load(_ request: Int, _ result: DataState<CoursesForDashboardDTO>) async {
        let load = await startLoad()
        server.answer(request, with: result)
        await load.value
    }

    func testFailedFirstLoadShowsTheErrorState() async {
        await load(0, failure)

        guard case .failure = model.coursesForDashboard else {
            XCTFail("Got \(model.coursesForDashboard)")
            return
        }
        XCTAssertFalse(model.showError)
    }

    func testFailedRefreshKeepsTheCoursesAndShowsAnAlert() async {
        await load(0, courses("Kept"))
        await load(1, failure)

        XCTAssertEqual(shownTitles, ["Kept"])
        XCTAssertEqual(model.error?.title, "Offline")
        XCTAssertTrue(model.showError)
    }

    func testFailedRefreshBehindAnotherScreenShowsNoAlert() async {
        await load(0, courses("Kept"))
        let refresh = await startLoad()
        isCovered = true
        server.answer(1, with: failure)
        await refresh.value

        XCTAssertEqual(shownTitles, ["Kept"])
        XCTAssertFalse(model.showError)
    }

    func testFailedRefreshOfAnEndedLoginShowsNoAlert() async {
        await load(0, courses("Kept"))
        let refresh = await startLoad()
        sessionID = UUID()
        server.answer(1, with: failure)
        await refresh.value

        XCTAssertEqual(shownTitles, ["Kept"])
        XCTAssertFalse(model.showError)
    }

    func testCancelledRefreshChangesNothing() async {
        await load(0, courses("Kept"))
        for (request, result) in [(1, failure), (2, courses("Ignored"))] {
            let refresh = await startLoad()
            refresh.cancel()
            server.answer(request, with: result)
            await refresh.value
        }

        XCTAssertEqual(shownTitles, ["Kept"])
        XCTAssertFalse(model.showError)
    }

    func testLateAnswerDoesNotReplaceANewerOne() async {
        let old = await startLoad()
        let new = await startLoad()
        server.answer(1, with: courses("New"))
        await new.value
        server.answer(0, with: courses("Old"))
        await old.value

        XCTAssertEqual(shownTitles, ["New"])
    }

    func testOlderAnswerIsShownWhenTheNewerLoadWasCancelledOrFailed() async {
        let old = await startLoad()
        let cancelled = await startLoad()
        cancelled.cancel()
        server.answer(1, with: failure)
        await cancelled.value
        let failed = await startLoad()
        server.answer(2, with: failure)
        await failed.value
        server.answer(0, with: courses("Old"))
        await old.value

        XCTAssertEqual(shownTitles, ["Old"])
    }

    func testCoursesAreSortedLikeInAnyOtherList() async {
        await load(0, courses("beta", "Alpha 10", "Zeta", "Ähren", "Alpha 2", nil, " "))

        XCTAssertEqual(shownTitles, ["Ähren", "Alpha 2", "Alpha 10", "beta", nil, " ", "Zeta"])
    }

    func testCourseWithoutTitleIsFoundByItsPlaceholder() async {
        await load(0, courses("Alpha", nil))
        model.searchText = "without"

        XCTAssertEqual(model.filteredCourses.map(\.course.displayTitle), ["Course without title"])
    }

    func testRecentCoursesStartWithTheLastOpenedOne() async {
        await load(0, courses("A", "B", "C", "D"))
        model.addToRecents(courseId: 1)
        model.addToRecents(courseId: 4)
        model.addToRecents(courseId: 2)
        model.addToRecents(courseId: 1)

        XCTAssertEqual(model.recentCourses.map(\.id), [1, 2, 4])
    }

    func testARecentCourseIsNotListedASecondTime() async {
        await load(0, courses("A", "B", "C", "D"))
        model.addToRecents(courseId: 2)

        XCTAssertEqual(model.otherCourses.map(\.id), [1, 3, 4])
    }

    func testASearchListsTheRecentCoursesToo() async {
        await load(0, courses("A", "B", "C", "D"))
        model.addToRecents(courseId: 2)
        model.searchText = "B"

        XCTAssertEqual(model.otherCourses.map(\.id), [2])
    }
}
