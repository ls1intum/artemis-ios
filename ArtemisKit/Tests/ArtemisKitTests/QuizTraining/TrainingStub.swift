import Common
import SharedModels
import XCTest
@testable import Quiz

/// Serves prepared training pages and records what the session engine asks for.
@MainActor
final class TrainingStub: QuizService {
    var isCurrent = true
    var pages: [TrainingPage]
    private(set) var requests: [TrainingPageRequest] = []
    private(set) var submits = 0
    private(set) var answers: [DTO.SubmittedAnswerFromLiveClient] = []
    var failPage = false
    var failSubmit = false
    var pauseSubmit = false
    var pendingSubmit: CheckedContinuation<Void, Never>?
    var leaderboard: DataState<DTO.LeaderboardWithCurrentUserEntry> = .loading
    var visibility: DataState<Bool?> = .loading
    var failVisibilityUpdate = false
    private(set) var visibilityWrites: [Bool] = []

    private let identity = TrainingSessionIdentity(baseURL: URL(string: "https://training.example")!, login: "student")

    init(pages: [TrainingPage]) {
        self.pages = pages
    }

    func makeModel(courseId: Int = 7) -> QuizTrainingViewModel {
        QuizTrainingViewModel(courseId: courseId, quizService: self, currentIdentity: { [self] in
            isCurrent ? identity : nil
        })
    }

    // A main actor method has to say so to witness an async requirement, or it counts as nonisolated.
    @MainActor
    func loadTrainingPage(courseId: Int, request: TrainingPageRequest) async -> DataState<TrainingPage> {
        requests.append(request)
        if failPage { return .failure(error: .init(title: "offline")) }
        return .done(response: pages.removeFirst())
    }

    @MainActor
    func submitTrainingAnswer(
        courseId: Int,
        questionId: Int64,
        isRated: Bool,
        answer: DTO.SubmittedAnswerFromLiveClient
    ) async -> DataState<DTO.SubmittedAnswerAfterEvaluation> {
        submits += 1
        answers.append(answer)
        if pauseSubmit { await withCheckedContinuation { pendingSubmit = $0 } }
        if failSubmit { return .failure(error: .init(title: "connection lost")) }
        let json = #"{"type":"multiple-choice","quizQuestion":{"id":\#(questionId),"type":"multiple-choice"},"scoreInPoints":0}"#
        do {
            return .done(response: try JSONDecoder().decode(DTO.SubmittedAnswerAfterEvaluation.self, from: Data(json.utf8)))
        } catch {
            return .failure(error: .init(title: error.localizedDescription))
        }
    }

    @MainActor
    func loadServerTime() async -> DataState<Date> { .loading }
    @MainActor
    func startParticipation(exerciseId: Int) async -> DataState<DTO.StudentQuizParticipation> { .loading }
    @MainActor
    func joinBatch(exerciseId: Int, password: String?) async -> DataState<DTO.QuizBatch> { .loading }
    @MainActor
    func saveOrSubmitForLiveMode(
        exerciseId: Int,
        submit: Bool,
        answers: [DTO.SubmittedAnswerFromLiveClient]
    ) async -> DataState<DTO.QuizSubmissionBeforeEvaluation> { .loading }
    @MainActor
    func submitForPractice(
        exerciseId: Int,
        answers: [DTO.SubmittedAnswerFromStudent]
    ) async -> DataState<DTO.ResultAfterEvaluationWithSubmission> { .loading }
    @MainActor
    func loadLeaderboard(courseId: Int) async -> DataState<DTO.LeaderboardWithCurrentUserEntry> { leaderboard }
    @MainActor
    func loadLeaderboardVisibility() async -> DataState<Bool?> { visibility }

    @MainActor
    func updateLeaderboardVisibility(_ isVisible: Bool) async -> DataState<Bool> {
        visibilityWrites.append(isVisible)
        if failVisibilityUpdate { return .failure(error: .init(title: "offline")) }
        visibility = .done(response: isVisible)
        return .done(response: isVisible)
    }
}
