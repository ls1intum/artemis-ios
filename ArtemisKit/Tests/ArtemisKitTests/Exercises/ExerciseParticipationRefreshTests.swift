import Common
import SharedModels
import SharedServices
import XCTest
@testable import CourseView

/// Starting an exercise creates a participation on the server. The exercise has to show it when the student comes back
/// from the participation, and so has the list that opened the exercise.
@MainActor
final class ExerciseParticipationRefreshTests: XCTestCase {
    private struct ExerciseServiceFake: ExerciseService {
        let answer: @MainActor @Sendable () async -> DataState<Exercise>

        func getExercise(exerciseId: Int) async -> DataState<Exercise> { await answer() }
        func getExerciseForAssessment(exerciseId: Int) async -> DataState<Exercise> { .loading }
        func getExerciseStatsForDashboard(exerciseId: Int) async -> DataState<ExerciseStatistics> { .loading }
        func getExerciseStatsForAssessmentDashboard(exerciseId: Int) async -> DataState<ExerciseStatsForAssessmentDashboard> {
            .loading
        }
    }

    private func textExercise(participating: Bool) throws -> Exercise {
        let participations = participating
            ? #", "studentParticipations": [{"type": "student", "id": 20, "initializationState": "INITIALIZED", "testRun": false}]"#
            : ""
        let json = #"{"type": "text", "id": 10, "title": "Essay", "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY"\#(participations)}"#
        return try JSONDecoder().decode(Exercise.self, from: Data(json.utf8))
    }

    func testReturningFromTheParticipationShowsTheStartedExercise() async throws {
        let started = try textExercise(participating: true)
        let model = ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: .done(response: try textExercise(participating: false)),
            exerciseService: ExerciseServiceFake(answer: { .done(response: started) }))
        await model.loadExercise()
        XCTAssertNil(model.participationId)

        await model.participationDidEnd()

        XCTAssertEqual(model.participationId, 20)
        XCTAssertEqual(model.exercise.value?.baseExercise.studentParticipations?.first?.baseParticipation.initializationState,
                       .initialized)
    }

    func testListIsToldAboutTheStartedExercise() async throws {
        var refreshes = 0
        let started = try textExercise(participating: true)
        let model = ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: .done(response: try textExercise(participating: false)),
            exerciseService: ExerciseServiceFake(answer: { .done(response: started) }),
            participationDidChange: { refreshes += 1 })

        await model.participationDidEnd()

        XCTAssertEqual(refreshes, 1)
    }

    func testFailedRefreshKeepsTheExerciseAndTheKnownParticipation() async throws {
        var refreshes = 0
        let shown = try textExercise(participating: false)
        let model = ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: .done(response: shown),
            exerciseService: ExerciseServiceFake(answer: { .failure(error: UserFacingError(title: "offline")) }),
            participationDidChange: { refreshes += 1 })
        model.participationId = 20

        await model.participationDidEnd()

        XCTAssertEqual(model.exercise.value?.id, 10)
        XCTAssertEqual(model.participationId, 20)
        XCTAssertEqual(refreshes, 0)
    }

    func testAnswerFromBeforeTheParticipationDoesNotRemoveIt() async throws {
        let (olderAnswer, releaseOlderAnswer) = AsyncStream<Void>.makeStream()
        let (olderRequest, olderRequestStarted) = AsyncStream<Void>.makeStream()
        let shown = try textExercise(participating: false)
        var requests = 0
        let model = ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: .done(response: shown),
            exerciseService: ExerciseServiceFake(answer: {
                requests += 1
                guard requests == 1 else { return .failure(error: UserFacingError(title: "offline")) }
                olderRequestStarted.finish()
                for await _ in olderAnswer {}
                return .done(response: shown)
            }))
        let olderRefresh = Task { await model.refreshExercise() }
        for await _ in olderRequest {}
        model.participationId = 20

        await model.participationDidEnd()
        releaseOlderAnswer.finish()
        _ = await olderRefresh.value

        XCTAssertEqual(model.participationId, 20)
    }

    func testOlderFailureDoesNotReplaceANewerOne() async {
        let (olderAnswer, releaseOlderAnswer) = AsyncStream<Void>.makeStream()
        let (olderRequest, olderRequestStarted) = AsyncStream<Void>.makeStream()
        var requests = 0
        let model = ExerciseDetailViewModel(
            courseId: 1, exerciseId: 10, exercise: .loading,
            exerciseService: ExerciseServiceFake(answer: {
                requests += 1
                guard requests == 1 else { return .failure(error: UserFacingError(title: "newer")) }
                olderRequestStarted.finish()
                for await _ in olderAnswer {}
                return .failure(error: UserFacingError(title: "older"))
            }))
        let olderRefresh = Task { await model.refreshExercise() }
        for await _ in olderRequest {}

        await model.refreshExercise()
        releaseOlderAnswer.finish()
        _ = await olderRefresh.value

        guard case .failure(let error) = model.exercise else {
            XCTFail("The exercise is not failed")
            return
        }
        XCTAssertEqual(error.title, "newer")
    }
}
