import APIClient
import Common
import SharedModels
import XCTest
@testable import Quiz

@MainActor
final class LiveQuizStartTests: XCTestCase {
    private static let liveQuiz = #"{"quizQuestionsType":"live-quiz","exercise":{"quizQuestions":[]}}"#
    private let service = LiveQuizStub()

    func testJoiningARunningBatchWithAPasswordLoadsTheQuiz() async throws {
        service.joinedBatch = .done(response: .init(id: 9, started: true))
        service.participation = .done(response: try participation(Self.liveQuiz))
        let viewModel = makeViewModel()

        await viewModel.joinBatch(password: "1234")

        guard case .liveQuiz = viewModel.participation.value else {
            XCTFail("The questions are not loaded")
            return
        }
        XCTAssertNil(viewModel.batchStartError)
    }

    func testABatchThatStartsWhileItIsJoinedIsLoaded() async throws {
        service.joinedBatch = .done(response: .init(id: 9, started: false))
        service.participation = .done(response: try participation(Self.liveQuiz))
        let viewModel = makeViewModel()

        await viewModel.joinBatch(password: "1234")

        XCTAssertNotNil(viewModel.participation.value)
    }

    func testJoiningEndsWithTheScreen() async {
        service.joinedBatch = .done(response: .init(id: 9, started: true))
        var subscriptions = 0
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: service, subscribe: { _ in
            subscriptions += 1
            return AsyncStream { $0.finish() }
        }, connectionStates: { AsyncStream { $0.finish() } })
        await viewModel.close()

        await viewModel.joinBatch()
        await Task.yield()

        XCTAssertEqual(subscriptions, 0)
        XCTAssertNil(viewModel.participation.value)
    }

    func testALateAnswerDoesNotReplaceTheRunningQuiz() async throws {
        service.participation = .done(response: try waitingParticipation(start: .distantFuture))
        service.holdsStart = true
        let viewModel = makeViewModel()
        let refresh = Task { await viewModel.startParticipation() }
        await waitUntil("The request runs") { self.service.heldStart != nil }

        // The message about the start arrives first.
        viewModel.participation = .done(response: try participation(Self.liveQuiz))
        service.releaseStart()
        await refresh.value

        guard case .liveQuiz = viewModel.participation.value else {
            XCTFail("The questions are gone")
            return
        }
    }

    func testALateAnswerWithoutEvaluationDoesNotReplaceTheResults() async throws {
        let answer = #"{"type":"short-answer","submittedTexts":[]}"#
        service.participation = .done(response: try participation("""
        {"quizQuestionsType":"after-quiz-end","submissions":[{"submittedAnswers":[\(answer)],"results":[{}]}]}
        """))
        service.holdsStart = true
        let viewModel = makeViewModel()
        let refresh = Task { await viewModel.startParticipation() }
        await waitUntil("The request runs") { self.service.heldStart != nil }

        // The message with the evaluation arrives first.
        viewModel.participation = .done(response: try participation(#"{"quizQuestionsType":"after-quiz-end"}"#))
        viewModel.lastSubmissionResults = .done(response: [])
        service.releaseStart()
        await refresh.value

        XCTAssertTrue(viewModel.hasSubmitted)
        XCTAssertFalse(viewModel.waitingForResults)
    }

    func testAnOverdueStartIsLoadedOnceMore() async throws {
        service.participation = .done(response: try waitingParticipation(start: .now.addingTimeInterval(-60)))
        let viewModel = makeViewModel()
        await viewModel.startParticipation()

        try XCTUnwrap(viewModel.startRefreshTimer).fire()
        await waitUntil("The quiz is loaded again") { self.service.startCount == 2 && !viewModel.loadingQuizStart }

        XCTAssertNil(viewModel.startRefreshTimer, "Without a start the server must not be asked all the time")
    }

    func testSolutionsShowTheAnswersOfTheStudent() async throws {
        let answer = #"{"type":"short-answer","quizQuestion":{"type":"short-answer","id":7},"submittedTexts":[{"text":"Paris","spot":{"id":71}}]}"#
        service.participation = .done(response: try participation("""
        {"quizQuestionsType":"after-quiz-end","submissions":[{"submittedAnswers":[\(answer)],"results":[{"id":1,"score":50}]}]}
        """))
        let viewModel = makeViewModel()

        await viewModel.startParticipation()

        guard case .shortAnswer(let shown) = viewModel.getAnswer(for: 7) else {
            XCTFail("The answer is missing")
            return
        }
        XCTAssertEqual(shown.submittedTexts?.map(\.text), ["Paris"])
    }

    func testTheQuizIsLoadedWhenTheStartMessageDoesNotArrive() async throws {
        let start = Date.now.addingTimeInterval(600)
        service.participation = .done(response: try waitingParticipation(start: start))
        let viewModel = makeViewModel()
        await viewModel.startParticipation()
        let timer = try XCTUnwrap(viewModel.startRefreshTimer)
        XCTAssertEqual(timer.fireDate.timeIntervalSince(start), 5, accuracy: 1)
        service.participation = .done(response: try participation(Self.liveQuiz))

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

    func testPointsOfTheLeaguesDoNotOverlap() {
        XCTAssertEqual(League.allCases.map(\.pointsText), ["0–49", "50–149", "150–299", "300–499", "500+"])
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
