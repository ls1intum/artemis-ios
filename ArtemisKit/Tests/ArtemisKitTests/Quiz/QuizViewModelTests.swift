import Common
import SharedModels
import XCTest
@testable import Quiz

@MainActor
final class QuizViewModelTests: XCTestCase {
    private let failure = UserFacingError(title: "Request failed")

    func testTrainingLoadsTheFirstPageOfTheCourseThroughTheService() async {
        let service = QuizServiceStub()
        service.trainingPage = .done(response: TrainingPage(questions: [], hasNext: false))
        let viewModel = trainingViewModel(courseId: 7, service: service)

        await viewModel.loadQuestions()

        XCTAssertEqual(service.loadedTrainingPages, [LoadedTrainingPage(courseId: 7, request: TrainingPageRequest())])
        XCTAssertEqual(viewModel.phase, .empty)
    }

    func testTrainingOffersARetryWhenThePageCannotBeLoaded() async {
        let service = QuizServiceStub()
        service.trainingPage = .failure(error: failure)
        let viewModel = trainingViewModel(courseId: 7, service: service)

        await viewModel.loadQuestions()

        XCTAssertEqual(viewModel.phase, .pageFailure)
        XCTAssertNil(viewModel.currentQuestion)
    }

    func testTrainingSubmitsTheAnswerWithItsQuestionAndRating() async throws {
        let service = QuizServiceStub()
        service.trainingPage = .done(response: TrainingPage(questions: [try ratedQuestion(id: 42)], hasNext: false))
        service.trainingAnswer = .failure(error: failure)
        let viewModel = trainingViewModel(courseId: 7, service: service)
        await viewModel.loadQuestions()
        let answer = DTO.SubmittedAnswerFromLiveClient.multipleChoice(
            .init(selectedOptions: [], _type: .multipleChoice))

        await viewModel.submitAnswer(questionId: 42, isRated: true, answer: answer)

        let submitted = try XCTUnwrap(service.submittedTrainingAnswers.first)
        XCTAssertEqual(service.submittedTrainingAnswers.count, 1)
        XCTAssertEqual([submitted.courseId, Int(submitted.questionId)], [7, 42])
        XCTAssertTrue(submitted.isRated)
        XCTAssertEqual(viewModel.phase, .uncertain)
        XCTAssertFalse(viewModel.hasSubmitted)
    }

    func testLeaderboardLoadsTheLeaderboardOfTheCourse() async {
        let service = QuizServiceStub()
        service.leaderboard = .failure(error: failure)
        let viewModel = LeaderboardViewModel(courseId: 3, quizService: service)

        await viewModel.loadLeaderboard()

        XCTAssertEqual(service.loadedLeaderboardCourseIds, [3])
        XCTAssertNil(viewModel.leaderboardData.value)
    }

    func testParticipationShowsTheErrorWhenJoiningTheBatchFails() async {
        let service = QuizServiceStub()
        service.joinedBatch = .failure(error: failure)
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: service)

        await viewModel.joinBatch(password: "secret")

        XCTAssertEqual(service.joinedBatches.map(\.exerciseId), [5])
        XCTAssertEqual(service.joinedBatches.map(\.password), ["secret"])
        XCTAssertEqual(viewModel.batchStartError, String(localized: .joinQuizWithPasswordFailed))
    }

    func testLiveSubmissionFailureIsNotReportedAsSuccess() async throws {
        let service = QuizServiceStub()
        service.liveSubmission = .failure(error: failure)
        // Without a due date or a participation the quiz can be started live.
        let exercise = QuizExercise(id: 5)
        let viewModel = QuizParticipationViewModel(exercise: exercise, courseId: 3, quizService: service)
        XCTAssertTrue(viewModel.isLiveQuiz)

        await viewModel.submit()

        XCTAssertEqual(service.liveSubmissions, [LiveSubmission(exerciseId: 5, submit: true)])
        XCTAssertTrue(service.practiceSubmissions.isEmpty)
        XCTAssertFalse(try XCTUnwrap(viewModel.submissionSuccessful))
    }

    func testPracticeSubmissionFailureIsNotReportedAsSuccess() async throws {
        let service = QuizServiceStub()
        service.practiceSubmission = .failure(error: failure)
        // A quiz whose due date has passed can only be practiced.
        var exercise = QuizExercise(id: 5)
        exercise.dueDate = Date(timeIntervalSince1970: 0)
        let viewModel = QuizParticipationViewModel(exercise: exercise, courseId: 3, quizService: service)
        XCTAssertFalse(viewModel.isLiveQuiz)

        await viewModel.submit()

        XCTAssertEqual(service.practiceSubmissions, [5])
        XCTAssertTrue(service.liveSubmissions.isEmpty)
        XCTAssertFalse(try XCTUnwrap(viewModel.submissionSuccessful))
        XCTAssertFalse(viewModel.hasSubmitted)
    }
}

fileprivate extension QuizViewModelTests {
    func trainingViewModel(courseId: Int, service: QuizService) -> QuizTrainingViewModel {
        let identity = TrainingSessionIdentity(baseURL: URL(string: "https://quiz.example")!, login: "student")
        return QuizTrainingViewModel(courseId: courseId, quizService: service, currentIdentity: { identity })
    }

    func ratedQuestion(id: Int) throws -> DTO.QuizQuestionTraining {
        let json = """
        {"id":\(id),"isRated":true,"isNewSession":false,"questionIds":[],
        "quizQuestionWithSolutionDTO":{"type":"multiple-choice","id":\(id),"title":"Question","points":1,"answerOptions":[{"id":2}]}}
        """
        return try JSONDecoder().decode(DTO.QuizQuestionTraining.self, from: Data(json.utf8))
    }
}

private struct LoadedTrainingPage: Equatable {
    let courseId: Int
    let request: TrainingPageRequest
}

private struct TrainingAnswer: Equatable {
    let courseId: Int
    let questionId: Int64
    let isRated: Bool
    let answer: DTO.SubmittedAnswerFromLiveClient
}

private struct LiveSubmission: Equatable {
    let exerciseId: Int
    let submit: Bool
}

/// Answers every request with a configured result and records the arguments of the calls.
/// `@unchecked Sendable` because a test sets the answers before the view model runs and reads the recorded calls after it, on the main actor.
private final class QuizServiceStub: QuizService, @unchecked Sendable {
    var participation: DataState<DTO.StudentQuizParticipation> = .loading
    var joinedBatch: DataState<DTO.QuizBatch> = .loading
    var liveSubmission: DataState<DTO.QuizSubmissionBeforeEvaluation> = .loading
    var practiceSubmission: DataState<DTO.ResultAfterEvaluationWithSubmission> = .loading
    var trainingPage: DataState<TrainingPage> = .loading
    var trainingAnswer: DataState<DTO.SubmittedAnswerAfterEvaluation> = .loading
    var leaderboard: DataState<DTO.LeaderboardWithCurrentUserEntry> = .loading

    private(set) var joinedBatches: [(exerciseId: Int, password: String?)] = []
    private(set) var liveSubmissions: [LiveSubmission] = []
    private(set) var practiceSubmissions: [Int] = []
    private(set) var loadedTrainingPages: [LoadedTrainingPage] = []
    private(set) var loadedLeaderboardCourseIds: [Int] = []
    private(set) var submittedTrainingAnswers: [TrainingAnswer] = []

    func loadServerTime() async -> DataState<Date> { .loading }

    func startParticipation(exerciseId: Int) async -> DataState<DTO.StudentQuizParticipation> {
        participation
    }

    func joinBatch(exerciseId: Int, password: String?) async -> DataState<DTO.QuizBatch> {
        joinedBatches.append((exerciseId, password))
        return joinedBatch
    }

    func saveOrSubmitForLiveMode(
        exerciseId: Int,
        submit: Bool,
        answers: [DTO.SubmittedAnswerFromLiveClient]
    ) async -> DataState<DTO.QuizSubmissionBeforeEvaluation> {
        liveSubmissions.append(LiveSubmission(exerciseId: exerciseId, submit: submit))
        return liveSubmission
    }

    func submitForPractice(
        exerciseId: Int,
        answers: [DTO.SubmittedAnswerFromStudent]
    ) async -> DataState<DTO.ResultAfterEvaluationWithSubmission> {
        practiceSubmissions.append(exerciseId)
        return practiceSubmission
    }

    func loadTrainingPage(courseId: Int, request: TrainingPageRequest) async -> DataState<TrainingPage> {
        loadedTrainingPages.append(LoadedTrainingPage(courseId: courseId, request: request))
        return trainingPage
    }

    func submitTrainingAnswer(
        courseId: Int,
        questionId: Int64,
        isRated: Bool,
        answer: DTO.SubmittedAnswerFromLiveClient
    ) async -> DataState<DTO.SubmittedAnswerAfterEvaluation> {
        submittedTrainingAnswers.append(
            TrainingAnswer(courseId: courseId, questionId: questionId, isRated: isRated, answer: answer))
        return trainingAnswer
    }

    func loadLeaderboard(courseId: Int) async -> DataState<DTO.LeaderboardWithCurrentUserEntry> {
        loadedLeaderboardCourseIds.append(courseId)
        return leaderboard
    }

    func loadLeaderboardVisibility() async -> DataState<Bool?> { .loading }
    func updateLeaderboardVisibility(_ isVisible: Bool) async -> DataState<Bool> { .loading }
}
