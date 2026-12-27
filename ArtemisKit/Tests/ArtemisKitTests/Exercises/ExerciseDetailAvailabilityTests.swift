import Common
import SharedModels
import SharedServices
import XCTest
@testable import CourseView

@MainActor
final class ExerciseDetailAvailabilityTests: XCTestCase {
    private struct ExerciseServiceFake: ExerciseService {
        func getExercise(exerciseId: Int) async -> DataState<Exercise> { .failure(error: UserFacingError(title: "offline")) }
        func getExerciseForAssessment(exerciseId: Int) async -> DataState<Exercise> { .loading }
        func getExerciseStatsForDashboard(exerciseId: Int) async -> DataState<ExerciseStatistics> { .loading }
        func getExerciseStatsForAssessmentDashboard(exerciseId: Int) async -> DataState<ExerciseStatsForAssessmentDashboard> {
            .loading
        }
    }

    private func textExercise(dueDate: String?) throws -> Exercise {
        let due = dueDate.map { #", "dueDate": "\#($0)""# } ?? ""
        let json = #"{"type": "text", "id": 10, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY"\#(due)}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Exercise.self, from: Data(json.utf8))
    }

    private func model(exercise: DataState<Exercise>) -> ExerciseDetailViewModel {
        ExerciseDetailViewModel(courseId: 1, exerciseId: 10, exercise: exercise, exerciseService: ExerciseServiceFake())
    }

    private func errorTitle<T>(of state: DataState<T>) -> String? {
        guard case .failure(let error) = state else { return nil }
        return error.title
    }

    func testFailedRefreshKeepsTheShownExercise() async throws {
        let model = model(exercise: .done(response: try textExercise(dueDate: nil)))

        await model.refreshExercise()

        XCTAssertEqual(model.exercise.value?.id, 10)
    }

    func testFailedFirstLoadShowsTheError() async {
        let model = model(exercise: .loading)

        await model.loadExercise()

        XCTAssertEqual(errorTitle(of: model.exercise), "offline")
    }

    func testProblemStatementThatCouldNotBeLoadedIsAnErrorAndNotEmpty() async throws {
        let model = model(exercise: .done(response: try textExercise(dueDate: nil)))

        await model.loadRenderedProblemStatement(darkMode: false)
        await model.loadRenderedProblemStatement(darkMode: true)

        XCTAssertEqual(errorTitle(of: model.problemStatementRendered), "offline")
        XCTAssertEqual(errorTitle(of: model.problemStatementRenderedDark), "offline")
    }

    func testTextExerciseCannotBeStartedAfterTheDueDate() throws {
        XCTAssertFalse(model(exercise: .done(response: try textExercise(dueDate: "2001-01-01T00:00:00Z"))).isTextParticipationAvailable)
    }

    func testTextExerciseCanBeStartedBeforeOrWithoutADueDate() throws {
        XCTAssertTrue(model(exercise: .done(response: try textExercise(dueDate: "4001-01-01T00:00:00Z"))).isTextParticipationAvailable)
        XCTAssertTrue(model(exercise: .done(response: try textExercise(dueDate: nil))).isTextParticipationAvailable)
    }

    func testStartedTextExerciseCanBeOpenedAfterTheDueDate() throws {
        let model = model(exercise: .done(response: try textExercise(dueDate: "2001-01-01T00:00:00Z")))
        model.participationId = 20

        XCTAssertTrue(model.isTextParticipationAvailable)
    }
}
