import APIClient
import Common
import SharedModels
import XCTest
@testable import Quiz

@MainActor
final class LiveQuizStartTests: XCTestCase {
    private let service = LiveQuizStub()

    func testJoiningARunningBatchWithAPasswordLoadsTheQuiz() async throws {
        service.joinedBatch = .done(response: .init(id: 9, started: true))
        service.participation = .done(response: try participation(#"{"quizQuestionsType":"live-quiz","exercise":{"quizQuestions":[]}}"#))
        let viewModel = makeViewModel()

        await viewModel.joinBatch(password: "1234")

        guard case .liveQuiz = viewModel.participation.value else {
            XCTFail("The questions are not loaded")
            return
        }
        XCTAssertNil(viewModel.batchStartError)
    }

    func testJoiningABatchThatHasNotStartedWaits() async {
        service.joinedBatch = .done(response: .init(id: 9, started: false))
        let viewModel = makeViewModel()

        await viewModel.joinBatch(password: "1234")

        XCTAssertEqual(service.startCount, 0)
    }

    func testTheQuizIsLoadedWhenTheStartMessageDoesNotArrive() async throws {
        let start = Date.now.addingTimeInterval(600)
        service.participation = .done(response: try waitingParticipation(start: start))
        let viewModel = makeViewModel()
        await viewModel.startParticipation()
        let timer = try XCTUnwrap(viewModel.startRefreshTimer)
        XCTAssertEqual(timer.fireDate.timeIntervalSince(start), 5, accuracy: 1)
        service.participation = .done(response: try participation(#"{"quizQuestionsType":"live-quiz","exercise":{"quizQuestions":[]}}"#))

        timer.fire()
        await waitUntil("The quiz is loaded") {
            if case .liveQuiz = viewModel.participation.value { true } else { false }
        }

        XCTAssertNil(viewModel.startRefreshTimer)
    }

    func testAReconnectLoadsWhatWasMissed() async throws {
        service.participation = .done(response: try waitingParticipation(start: .distantFuture))
        let (states, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionState.self)
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: service,
                                                   subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { states })
        await viewModel.startParticipation()

        continuation.yield(.connected)
        continuation.yield(.disconnected)
        continuation.yield(.connecting)
        continuation.yield(.connected)
        continuation.finish()
        await viewModel.refreshAfterReconnects()

        XCTAssertEqual(service.startCount, 2)
    }

    func testTimesFollowTheClockOfTheServer() async throws {
        service.serverTime = .done(response: Date.now.addingTimeInterval(120))
        let viewModel = makeViewModel()
        await viewModel.startParticipation()
        let start = Date(timeIntervalSince1970: 1_000_000)

        XCTAssertEqual(viewModel.deviceDate(of: start).timeIntervalSince(start), -120, accuracy: 5)
    }

    func testAQuizThatEndedMeanwhileShowsItsSolutions() async throws {
        service.participation = .done(response: try participation(#"{"quizQuestionsType":"after-quiz-end","exercise":{"quizQuestions":[]}}"#))
        let viewModel = makeViewModel()

        await viewModel.startParticipation()

        XCTAssertTrue(viewModel.hasSubmitted)
        XCTAssertFalse(viewModel.waitingForResults)
    }

    func testAnEndedQuizWaitsForItsEvaluation() async throws {
        let answer = #"{"type":"short-answer","submittedTexts":[]}"#
        service.participation = .done(response: try participation("""
        {"quizQuestionsType":"after-quiz-end","submissions":[{"submittedAnswers":[\(answer)],"results":[{}]}]}
        """))
        let viewModel = makeViewModel()
        await viewModel.startParticipation()
        XCTAssertFalse(viewModel.hasSubmitted)
        XCTAssertTrue(viewModel.waitingForResults)

        service.participation = .done(response: try participation("""
        {"quizQuestionsType":"after-quiz-end","submissions":[{"submittedAnswers":[\(answer)],"results":[{"id":1,"score":50}]}]}
        """))
        await viewModel.startParticipation()

        XCTAssertTrue(viewModel.hasSubmitted)
        XCTAssertFalse(viewModel.waitingForResults)
    }

    func testABatchThatEndedDoesNotStartAgain() async throws {
        service.participation = .done(response: try participation("""
        {"quizQuestionsType":"live-quiz","exercise":{"quizQuestions":[],"quizBatches":[{"id":9,"started":true,"ended":true}]}}
        """))
        let viewModel = makeViewModel()

        await viewModel.startParticipation()

        XCTAssertTrue(viewModel.waitingForResults)
    }

    func testServerTimeIsReadWithAnyNumberOfDigits() {
        let second = Date(timeIntervalSince1970: 1_798_216_756)
        XCTAssertEqual(QuizServerTime.date(from: "2026-12-25T16:39:16Z"), second)
        XCTAssertEqual(QuizServerTime.date(from: "2026-12-25T16:39:16.500367062Z\n"), second.addingTimeInterval(0.5))
        XCTAssertNil(QuizServerTime.date(from: "<html></html>"))
    }

    func testHighestLeagueHasNoNextLeague() {
        XCTAssertEqual(League.bronze.nextLeagueScore, 50)
        XCTAssertNil(League.apex.nextLeagueScore)
    }
}

private extension LiveQuizStartTests {
    func makeViewModel() -> QuizParticipationViewModel {
        // Without a due date or a participation the quiz can be started live.
        QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: service,
                                   subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { AsyncStream { $0.finish() } })
    }

    func waitingParticipation(start: Date) throws -> DTO.StudentQuizParticipation {
        .beforeQuizStart(.init(exercise: .init(quizBatches: [.init(id: 9, startTime: start, started: false)]), quizQuestionsType: .beforeQuizStart))
    }

    func participation(_ json: String) throws -> DTO.StudentQuizParticipation {
        try JSONDecoder().decode(DTO.StudentQuizParticipation.self, from: Data(json.utf8))
    }
}
