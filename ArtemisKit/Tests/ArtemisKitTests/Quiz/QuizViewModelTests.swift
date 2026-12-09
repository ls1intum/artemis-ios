import Common
import SharedModels
import XCTest
@testable import Quiz

@MainActor
final class QuizViewModelTests: XCTestCase {
    private let failure = UserFacingError(title: "Request failed")

    func testTrainingLoadsTheQuestionsOfTheCourseThroughTheService() async throws {
        let service = QuizServiceStub()
        service.trainingQuestions = .done(response: [])
        let viewModel = QuizTrainingViewModel(courseId: 7, quizService: service)

        await viewModel.loadQuestions()

        XCTAssertEqual(service.loadedTrainingCourseIds, [7])
        XCTAssertEqual(try XCTUnwrap(viewModel.questions.value).count, 0)
    }

    func testTrainingKeepsTheFailureWhenTheQuestionsCannotBeLoaded() async {
        let service = QuizServiceStub()
        service.trainingQuestions = .failure(error: failure)
        let viewModel = QuizTrainingViewModel(courseId: 7, quizService: service)

        await viewModel.loadQuestions()

        XCTAssertNil(viewModel.questions.value)
        guard case .failure = viewModel.questions else {
            XCTFail("Expected the failure of the service, got \(viewModel.questions)")
            return
        }
    }

    func testTrainingSubmitsTheAnswerWithItsQuestionAndRating() async {
        let service = QuizServiceStub()
        service.trainingAnswer = .failure(error: failure)
        let viewModel = QuizTrainingViewModel(courseId: 7, quizService: service)
        let answer = DTO.SubmittedAnswerFromLiveClient.multipleChoice(
            .init(selectedOptions: [], _type: .multipleChoice))

        await viewModel.submitAnswer(questionId: 42, isRated: false, answer: answer)

        XCTAssertEqual(service.submittedTrainingAnswers,
                       [TrainingAnswer(courseId: 7, questionId: 42, isRated: false, answer: answer)])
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
        XCTAssertEqual(viewModel.batchStartError, failure.localizedDescription)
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
private final class QuizServiceStub: QuizService {
    var participation: DataState<DTO.StudentQuizParticipation> = .loading
    var joinedBatch: DataState<DTO.QuizBatch> = .loading
    var liveSubmission: DataState<DTO.QuizSubmissionBeforeEvaluation> = .loading
    var practiceSubmission: DataState<DTO.ResultAfterEvaluationWithSubmission> = .loading
    var trainingQuestions: DataState<[DTO.QuizQuestionTraining]> = .loading
    var trainingAnswer: DataState<DTO.SubmittedAnswerAfterEvaluation> = .loading
    var leaderboard: DataState<DTO.LeaderboardWithCurrentUserEntry> = .loading

    private(set) var joinedBatches: [(exerciseId: Int, password: String?)] = []
    private(set) var liveSubmissions: [LiveSubmission] = []
    private(set) var practiceSubmissions: [Int] = []
    private(set) var loadedTrainingCourseIds: [Int] = []
    private(set) var loadedLeaderboardCourseIds: [Int] = []
    private(set) var submittedTrainingAnswers: [TrainingAnswer] = []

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

    func loadTrainingQuestions(courseId: Int) async -> DataState<[DTO.QuizQuestionTraining]> {
        loadedTrainingCourseIds.append(courseId)
        return trainingQuestions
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
}
