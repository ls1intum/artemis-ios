import Common
import SharedModels
import SharedServices
import XCTest
@testable import CourseView

/// Pull to refresh loads the exercise again. The web view of the problem statement hides its content while it loads and
/// only reports a load of its own, so a refresh may not mark it as loading, and it has to receive a changed text.
@MainActor
final class ProblemStatementRefreshTests: XCTestCase {
    private struct ExerciseServiceFake: ExerciseService {
        let answer: @Sendable () -> DataState<Exercise>

        func getExercise(exerciseId: Int) async -> DataState<Exercise> { answer() }
        func getExerciseForAssessment(exerciseId: Int) async -> DataState<Exercise> { .loading }
        func getExerciseStatsForDashboard(exerciseId: Int) async -> DataState<ExerciseStatistics> { .loading }
        func getExerciseStatsForAssessmentDashboard(exerciseId: Int) async -> DataState<ExerciseStatsForAssessmentDashboard> {
            .loading
        }
    }

    private struct ProblemStatementServiceFake: ProblemStatementService {
        var answer: @MainActor @Sendable (String, Bool) async -> DataState<String> = { markdown, darkMode in
            .done(response: ProblemStatementRefreshTests.html(markdown, darkMode: darkMode))
        }

        func getTestResults(participationId: Int, resultId: Int) async -> DataState<[ProblemStatementTestResult]> { .done(response: []) }

        func getRenderedProblemStatement(for markdown: String, testResults: [ProblemStatementTestResult], darkMode: Bool) async -> DataState<String> {
            await answer(markdown, darkMode)
        }
    }

    nonisolated private static func html(_ markdown: String, darkMode: Bool) -> String {
        "<p class='\(darkMode ? "dark" : "light")'>\(markdown)</p>"
    }

    private func exercise(problemStatement: String?) throws -> Exercise {
        let text = problemStatement.map { #", "problemStatement": "\#($0)""# } ?? ""
        let json = #"{"type": "text", "id": 10, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY"\#(text)}"#
        return try JSONDecoder().decode(Exercise.self, from: Data(json.utf8))
    }

    private func model(refreshedProblemStatement: String?,
                       problemStatementService: ProblemStatementServiceFake = ProblemStatementServiceFake()) throws -> ExerciseDetailViewModel {
        let refreshed = try exercise(problemStatement: refreshedProblemStatement)
        return ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: .done(response: try exercise(problemStatement: "Old")),
            exerciseService: ExerciseServiceFake(answer: { .done(response: refreshed) }),
            problemStatementService: problemStatementService)
    }

    func testRefreshDoesNotHideTheShownProblemStatement() async throws {
        let model = try model(refreshedProblemStatement: "Old")
        await model.loadRenderedProblemStatement(darkMode: false)
        model.isWebViewLoading = false

        await model.refreshExerciseAndProblemStatement()

        XCTAssertFalse(model.isWebViewLoading)
        XCTAssertEqual(model.problemStatementRendered.value, Self.html("Old", darkMode: false))
    }

    func testReturningToTheExerciseDoesNotHideTheShownProblemStatement() async throws {
        let model = try model(refreshedProblemStatement: "Old")
        model.isWebViewLoading = false

        await model.loadExercise()

        XCTAssertFalse(model.isWebViewLoading)
    }

    func testRefreshRendersAChangedProblemStatementInEveryShownAppearance() async throws {
        let model = try model(refreshedProblemStatement: "New")
        await model.loadRenderedProblemStatement(darkMode: false)
        await model.loadRenderedProblemStatement(darkMode: true)

        await model.refreshExerciseAndProblemStatement()

        XCTAssertEqual(model.problemStatementRendered.value, Self.html("New", darkMode: false))
        XCTAssertEqual(model.problemStatementRenderedDark.value, Self.html("New", darkMode: true))
    }

    func testRefreshDoesNotRenderAnAppearanceThatWasNeverShown() async throws {
        let model = try model(refreshedProblemStatement: "New")
        await model.loadRenderedProblemStatement(darkMode: false)

        await model.refreshExerciseAndProblemStatement()

        XCTAssertNil(model.problemStatementRenderedDark.value)
    }

    func testARemovedProblemStatementDisappearsInEveryShownAppearance() async throws {
        let model = try model(refreshedProblemStatement: nil)
        await model.loadRenderedProblemStatement(darkMode: false)
        await model.loadRenderedProblemStatement(darkMode: true)

        await model.refreshExerciseAndProblemStatement()

        XCTAssertEqual(model.problemStatementRendered.value, "")
        XCTAssertEqual(model.problemStatementRenderedDark.value, "")
    }

    func testFailedRenderingKeepsTheShownProblemStatement() async throws {
        let service = ProblemStatementServiceFake { markdown, darkMode in
            markdown == "Old"
                ? .done(response: Self.html(markdown, darkMode: darkMode))
                : .failure(error: UserFacingError(title: "offline"))
        }
        let model = try model(refreshedProblemStatement: "New", problemStatementService: service)
        await model.loadRenderedProblemStatement(darkMode: false)

        await model.refreshExerciseAndProblemStatement()

        XCTAssertEqual(model.problemStatementRendered.value, Self.html("Old", darkMode: false))
    }

    func testRefreshDuringTheFirstRenderingShowsTheChangedProblemStatement() async throws {
        var refresh: (@MainActor () async -> Void)?
        let service = ProblemStatementServiceFake { markdown, darkMode in
            if markdown == "Old" {
                await refresh?()
            }
            return .done(response: Self.html(markdown, darkMode: darkMode))
        }
        let model = try model(refreshedProblemStatement: "New", problemStatementService: service)
        refresh = { await model.refreshExerciseAndProblemStatement() }

        await model.loadRenderedProblemStatement(darkMode: false)
        refresh = nil

        XCTAssertEqual(model.problemStatementRendered.value, Self.html("New", darkMode: false))
    }
}
