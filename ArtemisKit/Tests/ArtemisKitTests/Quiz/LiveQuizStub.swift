import Common
import Observation
import SharedModels
@testable import Quiz

/// Records what a live quiz sends and answers it with a prepared response, on request only after `release()`.
@MainActor
@Observable
final class LiveQuizStub: QuizService {
    struct Request: Equatable {
        let submit: Bool
        let answers: [DTO.SubmittedAnswerFromLiveClient]
    }

    /// The responses to the next requests. Without one, a request succeeds.
    var responses: [DataState<DTO.QuizSubmissionBeforeEvaluation>] = []
    var holdsRequests = false
    private(set) var requests: [Request] = []
    private(set) var held: CheckedContinuation<Void, Never>?

    func release() {
        held?.resume()
        held = nil
    }

    // A main actor method has to say so to witness an async requirement, or it counts as nonisolated.
    @MainActor
    func saveOrSubmitForLiveMode(
        exerciseId: Int,
        submit: Bool,
        answers: [DTO.SubmittedAnswerFromLiveClient]
    ) async -> DataState<DTO.QuizSubmissionBeforeEvaluation> {
        requests.append(Request(submit: submit, answers: answers))
        let response = responses.isEmpty ? .done(response: .init(submitted: submit)) : responses.removeFirst()
        if holdsRequests {
            await withCheckedContinuation { held = $0 }
        }
        return response
    }

    @MainActor
    func startParticipation(exerciseId: Int) async -> DataState<DTO.StudentQuizParticipation> { .loading }
    @MainActor
    func joinBatch(exerciseId: Int, password: String?) async -> DataState<DTO.QuizBatch> { .loading }
    @MainActor
    func submitForPractice(
        exerciseId: Int,
        answers: [DTO.SubmittedAnswerFromStudent]
    ) async -> DataState<DTO.ResultAfterEvaluationWithSubmission> { .loading }
    @MainActor
    func loadTrainingPage(courseId: Int, request: TrainingPageRequest) async -> DataState<TrainingPage> { .loading }
    @MainActor
    func submitTrainingAnswer(
        courseId: Int,
        questionId: Int64,
        isRated: Bool,
        answer: DTO.SubmittedAnswerFromLiveClient
    ) async -> DataState<DTO.SubmittedAnswerAfterEvaluation> { .loading }
    @MainActor
    func loadLeaderboard(courseId: Int) async -> DataState<DTO.LeaderboardWithCurrentUserEntry> { .loading }
    @MainActor
    func loadLeaderboardVisibility() async -> DataState<Bool?> { .loading }
    @MainActor
    func updateLeaderboardVisibility(_ isVisible: Bool) async -> DataState<Bool> { .loading }
}
