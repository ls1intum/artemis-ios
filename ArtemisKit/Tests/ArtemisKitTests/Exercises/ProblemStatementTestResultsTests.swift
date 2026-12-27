import APIClient
import Common
import SharedModels
import SharedServices
import UserStore
import XCTest
@testable import CourseView

/// The tasks of a problem statement show the tests of the latest rated build.
@MainActor
final class ProblemStatementTestResultsTests: XCTestCase {
    private struct ExerciseServiceFake: ExerciseService {
        let answer: @MainActor @Sendable () async -> DataState<Exercise>

        func getExercise(exerciseId: Int) async -> DataState<Exercise> { await answer() }
        func getExerciseForAssessment(exerciseId: Int) async -> DataState<Exercise> { .loading }
        func getExerciseStatsForDashboard(exerciseId: Int) async -> DataState<ExerciseStatistics> { .loading }
        func getExerciseStatsForAssessmentDashboard(exerciseId: Int) async -> DataState<ExerciseStatsForAssessmentDashboard> {
            .loading
        }
    }

    /// Renders the test results that it receives, so that a test can compare what is shown.
    private struct ProblemStatementServiceFake: ProblemStatementService {
        var testResults: @MainActor @Sendable (Int, Int) async -> DataState<[ProblemStatementTestResult]>
        var willRender: @MainActor @Sendable () async -> Void = {}

        func getTestResults(participationId: Int, resultId: Int) async -> DataState<[ProblemStatementTestResult]> {
            await testResults(participationId, resultId)
        }

        func getRenderedProblemStatement(for markdown: String, testResults: [ProblemStatementTestResult], darkMode: Bool) async -> DataState<String> {
            await willRender()
            return .done(response: ProblemStatementTestResultsTests.html(testResults, darkMode: darkMode))
        }
    }

    nonisolated private static func html(_ testResults: [ProblemStatementTestResult], darkMode: Bool = false) -> String {
        "\(darkMode ? "dark" : "light") " + testResults.map { "\($0.testName) \($0.passed)" }.joined(separator: ", ")
    }

    nonisolated private static func testResult(of resultId: Int) -> ProblemStatementTestResult {
        ProblemStatementTestResult(testId: 1, testName: "test of \(resultId)", passed: true)
    }

    private func result(_ id: Int, day: Int, rated: Bool = true, assessmentType: String = "AUTOMATIC") -> String {
        #"{"id": \#(id), "rated": \#(rated), "completionDate": "2001-01-0\#(day)T00:00:00Z", "assessmentType": "\#(assessmentType)"}"#
    }

    private func exercise(type: String = "programming", results: String...) throws -> Exercise {
        let participationType = type == "programming" ? "programming" : "student"
        let json = #"""
        {"type": "\#(type)", "id": 10, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY", "problemStatement": "Text",
         "studentParticipations": [{"type": "\#(participationType)", "id": 20, "testRun": false,
           "submissions": [{"submissionExerciseType": "\#(type)", "id": 30, "results": [\#(results.joined(separator: ", "))]}]}]}
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Exercise.self, from: Data(json.utf8))
    }

    private func model(exercise: Exercise, refreshed: Exercise? = nil, service: ProblemStatementServiceFake? = nil) -> ExerciseDetailViewModel {
        let refreshed = refreshed ?? exercise
        return ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: .done(response: exercise),
            exerciseService: ExerciseServiceFake(answer: { .done(response: refreshed) }),
            problemStatementService: service ?? ProblemStatementServiceFake { _, resultId in .done(response: [Self.testResult(of: resultId)]) })
    }

    // MARK: Result

    func testLatestRatedBuildIsTheTestedResult() throws {
        let exercise = try exercise(results: result(41, day: 2), result(42, day: 3), result(43, day: 1), result(44, day: 4, rated: false))

        XCTAssertEqual(exercise.testedResult, TestedResult(participationId: 20, resultId: 42))
    }

    func testAIFeedbackIsNotTheTestedResult() throws {
        let exercise = try exercise(results: result(41, day: 1), result(42, day: 2, assessmentType: "AUTOMATIC_ATHENA"))

        XCTAssertEqual(exercise.testedResult?.resultId, 41)
    }

    func testOnlyProgrammingExercisesHaveATestedResult() throws {
        XCTAssertNil(try exercise(type: "text", results: result(41, day: 1)).testedResult)
    }

    // MARK: Problem statement

    func testProblemStatementShowsTheTestsOfTheResult() async throws {
        let model = model(exercise: try exercise(results: result(41, day: 1)))

        await model.loadRenderedProblemStatement(darkMode: false)

        XCTAssertEqual(model.problemStatementRendered.value, Self.html([Self.testResult(of: 41)]))
    }

    func testRefreshShowsTheTestsOfANewResultInEveryShownAppearance() async throws {
        let model = model(exercise: try exercise(results: result(41, day: 1)), refreshed: try exercise(results: result(41, day: 1), result(42, day: 2)))
        await model.loadRenderedProblemStatement(darkMode: false)
        await model.loadRenderedProblemStatement(darkMode: true)

        await model.refreshExerciseAndProblemStatement()

        XCTAssertEqual(model.problemStatementRendered.value, Self.html([Self.testResult(of: 42)]))
        XCTAssertEqual(model.problemStatementRenderedDark.value, Self.html([Self.testResult(of: 42)], darkMode: true))
    }

    func testRefreshDuringTheFirstRenderingShowsTheTestsOfTheNewResult() async throws {
        var refresh: (@MainActor () async -> Void)?
        let service = ProblemStatementServiceFake { _, resultId in
            if resultId == 41 {
                await refresh?()
            }
            return .done(response: [Self.testResult(of: resultId)])
        }
        let model = model(exercise: try exercise(results: result(41, day: 1)), refreshed: try exercise(results: result(42, day: 2)), service: service)
        refresh = { await model.refreshExerciseAndProblemStatement() }

        await model.loadRenderedProblemStatement(darkMode: false)
        refresh = nil

        XCTAssertEqual(model.problemStatementRendered.value, Self.html([Self.testResult(of: 42)]))
    }

    func testProblemStatementIsShownWhenItsTestResultsCannotBeLoaded() async throws {
        let service = ProblemStatementServiceFake { _, _ in .failure(error: UserFacingError(title: "offline")) }
        let model = model(exercise: try exercise(results: result(41, day: 1)), service: service)

        await model.loadRenderedProblemStatement(darkMode: false)

        XCTAssertEqual(model.problemStatementRendered.value, Self.html([]))
    }

    func testOlderLoadDoesNotReplaceTheAnswerOfANewerOne() async throws {
        let (olderAnswer, releaseOlderAnswer) = AsyncStream<Void>.makeStream()
        let (olderRequest, olderRequestStarted) = AsyncStream<Void>.makeStream()
        var requests = 0
        let service = ProblemStatementServiceFake { _, resultId in
            requests += 1
            guard requests == 1 else { return .done(response: [Self.testResult(of: resultId)]) }
            olderRequestStarted.finish()
            for await _ in olderAnswer {}
            return .failure(error: UserFacingError(title: "offline"))
        }
        let model = model(exercise: try exercise(results: result(41, day: 1)), service: service)
        let older = Task { await model.loadRenderedProblemStatement(darkMode: false) }
        for await _ in olderRequest {}

        await model.loadRenderedProblemStatement(darkMode: false)
        releaseOlderAnswer.finish()
        await older.value

        XCTAssertEqual(model.problemStatementRendered.value, Self.html([Self.testResult(of: 41)]))
    }

    func testOlderRefreshDoesNotReplaceTheResultOfANewerOne() async throws {
        let (olderAnswer, releaseOlderAnswer) = AsyncStream<Void>.makeStream()
        let (olderRequest, olderRequestStarted) = AsyncStream<Void>.makeStream()
        let older = try exercise(results: result(41, day: 1))
        let newer = try exercise(results: result(41, day: 1), result(42, day: 2))
        var requests = 0
        var testResultRequests = 0
        let model = ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: .done(response: older),
            exerciseService: ExerciseServiceFake {
                requests += 1
                guard requests == 1 else { return .done(response: newer) }
                olderRequestStarted.finish()
                for await _ in olderAnswer {}
                return .done(response: older)
            },
            problemStatementService: ProblemStatementServiceFake { _, resultId in
                testResultRequests += 1
                // The older refresh must not render at all, as a failure would remove the test results of the newer one.
                guard testResultRequests <= 2 else { return .failure(error: UserFacingError(title: "offline")) }
                return .done(response: [Self.testResult(of: resultId)])
            })
        await model.loadRenderedProblemStatement(darkMode: false)
        let olderRefresh = Task { await model.refreshExerciseAndProblemStatement() }
        for await _ in olderRequest {}

        await model.refreshExerciseAndProblemStatement()
        releaseOlderAnswer.finish()
        await olderRefresh.value

        XCTAssertEqual(model.exercise.value?.testedResult?.resultId, 42)
        XCTAssertEqual(model.problemStatementRendered.value, Self.html([Self.testResult(of: 42)]))
    }

    func testOlderRefreshDoesNotRenderTheOtherAppearanceAfterANewerOne() async throws {
        let (olderAnswer, releaseOlderAnswer) = AsyncStream<Void>.makeStream()
        let (olderRequest, olderRequestStarted) = AsyncStream<Void>.makeStream()
        var requests = 0
        let service = ProblemStatementServiceFake { _, resultId in
            requests += 1
            // Two requests of the first load, one of the older refresh and two of the newer one.
            guard requests <= 5 else { return .failure(error: UserFacingError(title: "offline")) }
            if requests == 3 {
                olderRequestStarted.finish()
                for await _ in olderAnswer {}
            }
            return .done(response: [Self.testResult(of: resultId)])
        }
        let model = model(exercise: try exercise(results: result(41, day: 1)), service: service)
        await model.loadRenderedProblemStatement(darkMode: false)
        await model.loadRenderedProblemStatement(darkMode: true)
        let olderRefresh = Task { await model.refreshExerciseAndProblemStatement() }
        for await _ in olderRequest {}

        await model.refreshExerciseAndProblemStatement()
        releaseOlderAnswer.finish()
        await olderRefresh.value

        XCTAssertEqual(model.problemStatementRenderedDark.value, Self.html([Self.testResult(of: 41)], darkMode: true))
    }

    func testLoadInOneAppearanceDoesNotEndTheLoadInTheOther() async throws {
        var loadDark: (@MainActor () async -> Void)?
        let service = ProblemStatementServiceFake { _, resultId in
            let load = loadDark
            loadDark = nil
            await load?()
            return .done(response: [Self.testResult(of: resultId)])
        }
        let model = model(exercise: try exercise(results: result(41, day: 1)), service: service)
        loadDark = { await model.loadRenderedProblemStatement(darkMode: true) }

        await model.loadRenderedProblemStatement(darkMode: false)

        XCTAssertEqual(model.problemStatementRendered.value, Self.html([Self.testResult(of: 41)]))
        XCTAssertEqual(model.problemStatementRenderedDark.value, Self.html([Self.testResult(of: 41)], darkMode: true))
    }

    // MARK: Session

    /// Reports how `APIClient` answers a request for the rendering when another login began during `load`.
    private func renderingRefusal(afterNewLoginDuring load: (ExerciseDetailViewModel) async -> Void) async throws -> APIClientError? {
        let session = UserSessionFactory.shared
        let wasLoggedIn = session.isLoggedIn
        session.setUserLoggedIn(isLoggedIn: true)
        RecordingURLProtocol.reset()
        URLProtocol.registerClass(RecordingURLProtocol.self)
        addTeardownBlock {
            URLProtocol.unregisterClass(RecordingURLProtocol.self)
            RecordingURLProtocol.reset()
            await Self.setLoggedIn(wasLoggedIn)
        }
        var refusal: APIClientError?
        let service = ProblemStatementServiceFake(testResults: { _, resultId in
            await Self.setLoggedIn(false)
            await Self.setLoggedIn(true)
            return .done(response: [Self.testResult(of: resultId)])
        }, willRender: {
            if case .failure(let error) = await APIClient().sendRequest(SessionProbeRequest()) {
                refusal = error
            }
        })
        await load(model(exercise: try exercise(results: result(41, day: 1)), service: service))
        return refusal
    }

    /// Ending a session clears the cookies and the URL cache, which the UI thread must not wait for.
    private static func setLoggedIn(_ isLoggedIn: Bool) async {
        await Task.detached(priority: .utility) {
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: isLoggedIn)
        }.value
    }

    private func modelWithNewLoginDuringRefresh(shown: DataState<Exercise>) throws -> ExerciseDetailViewModel {
        let session = UserSessionFactory.shared
        let wasLoggedIn = session.isLoggedIn
        session.setUserLoggedIn(isLoggedIn: true)
        addTeardownBlock { await Self.setLoggedIn(wasLoggedIn) }
        let refreshed = try exercise(results: result(42, day: 2))
        return ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: shown,
            exerciseService: ExerciseServiceFake {
                await Self.setLoggedIn(false)
                await Self.setLoggedIn(true)
                return .done(response: refreshed)
            },
            problemStatementService: ProblemStatementServiceFake { _, _ in .done(response: []) })
    }

    func testExerciseOfOneLoginIsNotShownToTheNext() async throws {
        let model = try modelWithNewLoginDuringRefresh(shown: .loading)

        await model.loadRenderedProblemStatement(darkMode: false)

        XCTAssertNil(model.exercise.value)
        XCTAssertNil(model.participationId)
        XCTAssertNil(model.problemStatementRendered.value)
    }

    func testParticipationOfOneLoginIsNotShownToTheNext() async throws {
        let model = try modelWithNewLoginDuringRefresh(shown: .loading)

        await model.participationDidEnd()

        XCTAssertNil(model.exercise.value)
        XCTAssertNil(model.participationId)
    }

    func testProblemStatementOfOneLoginIsNotShownToTheNext() async throws {
        let session = UserSessionFactory.shared
        let wasLoggedIn = session.isLoggedIn
        session.setUserLoggedIn(isLoggedIn: true)
        addTeardownBlock { await Self.setLoggedIn(wasLoggedIn) }
        let service = ProblemStatementServiceFake(testResults: { _, _ in .done(response: []) }, willRender: {
            await Self.setLoggedIn(false)
            await Self.setLoggedIn(true)
        })
        let model = model(exercise: try exercise(results: result(41, day: 1)), service: service)

        await model.loadRenderedProblemStatement(darkMode: false)

        XCTAssertNil(model.problemStatementRendered.value)
    }

    func testTestResultsOfOneLoginAreNotSentWithTheNext() async throws {
        let refusal = try await renderingRefusal { await $0.loadRenderedProblemStatement(darkMode: false) }

        XCTAssertEqual(refusal, .sessionEnded)
        XCTAssertEqual(RecordingURLProtocol.requests, [])
    }

    func testRefreshOfOneLoginSendsNothingWithTheNext() async throws {
        let refusal = try await renderingRefusal { model in
            model.problemStatementRendered = .done(response: "Text")
            await model.refreshExerciseAndProblemStatement()
        }

        XCTAssertEqual(refusal, .sessionEnded)
        XCTAssertEqual(RecordingURLProtocol.requests, [])
    }

    // MARK: Requests

    private struct SentRequest: Decodable, Equatable {
        struct TestResult: Decodable, Equatable {
            let testId: Int
            let testName: String
            let passed: Bool
        }

        let markdown: String
        let testResults: [TestResult]?
        let darkMode: Bool
        var inlineImages = true
    }

    private func sent(_ markdown: String, testResults: [ProblemStatementTestResult]) throws -> SentRequest {
        let request = ProblemStatementServiceImpl.GetRenderedProblemStatementRequest(markdown: markdown, testResults: testResults, darkMode: true)
        return try JSONDecoder().decode(SentRequest.self, from: JSONEncoder().encode(request))
    }

    func testRequestContainsOneResultForEachReferencedTest() throws {
        let markdown = "[task][Sort](<testid>1</testid>,<testid>2</testid>)"
        let results = [
            ProblemStatementTestResult(testId: 2, testName: "testSort", passed: false),
            ProblemStatementTestResult(testId: 2, testName: "testSort", passed: false),
            ProblemStatementTestResult(testId: 3, testName: "testOther", passed: true)
        ]

        XCTAssertEqual(try sent(markdown, testResults: results),
                       SentRequest(markdown: markdown, testResults: [.init(testId: 2, testName: "testSort", passed: false)], darkMode: true))
    }

    func testRequestAsksForEmbeddedImages() throws {
        // The page that shows the problem statement is not signed in, so it cannot load the images of the server itself.
        XCTAssertTrue(try sent("Text", testResults: []).inlineImages)
    }

    func testRequestWithoutReferencedTestsHasNoTestResults() throws {
        XCTAssertNil(try sent("Text", testResults: [Self.testResult(of: 41)]).testResults)
    }

    func testRequestLeavesOutMoreTestResultsThanTheServerAccepts() throws {
        func sentResults(_ count: Int) throws -> Int? {
            let markdown = (1...count).map { "<testid>\($0)</testid>" }.joined(separator: ",")
            let results = (1...count).map { ProblemStatementTestResult(testId: $0, testName: "test", passed: true) }
            return try sent(markdown, testResults: results).testResults?.count
        }

        XCTAssertEqual(try sentResults(100), 100)
        XCTAssertNil(try sentResults(101))
    }

    func testFeedbackWithoutTheOutcomeOfATestIsNoTestResult() throws {
        let json = #"""
        [{"id": 1, "positive": true, "type": "AUTOMATIC", "testCase": {"id": 5, "testName": "testSort", "visibility": "ALWAYS"}},
         {"id": 2, "positive": false, "type": "MANUAL"},
         {"id": 3, "type": "AUTOMATIC", "testCase": {"id": 6, "testName": "testOther"}}]
        """#
        let feedback = try JSONDecoder().decode([ProblemStatementServiceImpl.TestFeedback].self, from: Data(json.utf8))

        XCTAssertEqual(feedback.compactMap(\.testResult), [ProblemStatementTestResult(testId: 5, testName: "testSort", passed: true)])
    }
}
