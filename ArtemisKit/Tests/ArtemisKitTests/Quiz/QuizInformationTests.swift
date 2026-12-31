import APIClient
import Common
import Foundation
import SharedModels
import SwiftUI
import XCTest
@testable import Quiz

/// What a quiz tells about its connection, its instructions and its result.
@MainActor
final class QuizInformationTests: XCTestCase {
    func testConnectionStateIsShownAsSoonAsItIsKnown() async {
        let (states, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionState.self)
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: LiveQuizStub(),
                                                   subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { states })
        XCTAssertNil(viewModel.isConnected)

        let observation = Task { await viewModel.refreshAfterReconnects() }
        continuation.yield(.connected)
        await waitUntil("Connected") { viewModel.isConnected == true }
        continuation.yield(.disconnected)
        await waitUntil("Disconnected") { viewModel.isConnected == false }
        continuation.finish()
        await observation.value
    }

    func testALostConnectionIsShownWhileTheServerAnswers() async {
        let (states, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionState.self)
        let service = LiveQuizStub()
        service.holdsStart = true
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: service,
                                                   subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { states })
        viewModel.participation = .done(response: .beforeQuizStart(.init(exercise: .init(quizBatches: []), quizQuestionsType: .beforeQuizStart)))
        let observation = Task { await viewModel.refreshAfterReconnects() }

        continuation.yield(.disconnected)
        continuation.yield(.connected)
        await waitUntil("The request is sent") { service.startCount == 1 }
        continuation.yield(.disconnected)

        await waitUntil("Disconnected") { viewModel.isConnected == false }
        continuation.finish()
        service.releaseStart()
        await observation.value
    }

    func testALateAnswerDoesNotReplaceTheAnswerToALaterRequest() async {
        let service = LiveQuizStub()
        service.holdsStart = true
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: service,
                                                   subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { AsyncStream { $0.finish() } })
        let early = Task { await viewModel.startParticipation() }
        await waitUntil("The first request is sent") { service.heldStart != nil }

        service.holdsStart = false
        service.participation = .done(response: .beforeQuizStart(.init(exercise: .init(quizBatches: []), quizQuestionsType: .beforeQuizStart)))
        await viewModel.startParticipation()
        XCTAssertNotNil(viewModel.participation.value)

        service.releaseStart()
        await early.value
        XCTAssertNotNil(viewModel.participation.value)
    }

    func testALateClockDoesNotReplaceTheClockOfALaterRequest() async {
        let service = LiveQuizStub()
        service.holdsServerTime = true
        service.serverTime = .done(response: .now.addingTimeInterval(600))
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: service,
                                                   subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { AsyncStream { $0.finish() } })
        let early = Task { await viewModel.startParticipation() }
        await waitUntil("The first clock is requested") { service.heldServerTime != nil }

        service.holdsServerTime = false
        service.serverTime = .done(response: .now.addingTimeInterval(120))
        await viewModel.startParticipation()
        service.releaseServerTime()
        await early.value

        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(viewModel.deviceDate(of: start).timeIntervalSince(start), -120, accuracy: 5)
    }

    func testTotalScoreIsTheSumOfAllQuestions() throws {
        let viewModel = QuizViewModel()
        viewModel.lastSubmissionResults = .done(response: [try answer(question: 1, score: 1), try answer(question: 2, score: 0.5)])

        XCTAssertEqual(viewModel.totalScore(questionIds: [1, 2]), 1.5)
    }

    func testTotalScoreIsUnknownAsLongAsAQuestionHasNoScore() throws {
        let viewModel = QuizViewModel()
        XCTAssertNil(viewModel.totalScore(questionIds: [1, 2]))
        XCTAssertNil(viewModel.totalScore(questionIds: []))

        viewModel.lastSubmissionResults = .done(response: [try answer(question: 1, score: 1)])

        XCTAssertNil(viewModel.totalScore(questionIds: [1, 2]))
    }

    func testReviewOffersTheHintOfAQuestion() throws {
        XCTAssertNotEqual(try reviewImage(hint: #""Look again""#), try reviewImage(hint: "null"))
        XCTAssertEqual(try reviewImage(hint: #""""#), try reviewImage(hint: "null"))
    }

    func testInstructionTellsSingleFromMultipleChoice() throws {
        XCTAssertNotEqual(try questionImage(singleChoice: true), try questionImage(singleChoice: false))
    }
}

private extension QuizInformationTests {
    func answer(question: Int, score: Double) throws -> DTO.SubmittedAnswerAfterEvaluation {
        let json = #"{"type":"multiple-choice","quizQuestion":{"type":"multiple-choice","id":\#(question)},"scoreInPoints":\#(score)}"#
        return try JSONDecoder().decode(DTO.SubmittedAnswerAfterEvaluation.self, from: Data(json.utf8))
    }

    func question(_ fields: String) throws -> DTO.QuizQuestionWithSolution {
        let json = #"{"type":"multiple-choice","id":1,"title":"Question","points":1,"answerOptions":[]\#(fields)}"#
        return try JSONDecoder().decode(DTO.QuizQuestionWithSolution.self, from: Data(json.utf8))
    }

    func reviewImage(hint: String) throws -> Data {
        try image(of: QuizResultReview(questions: [try question(#","hint":\#(hint)"#)], answers: []))
    }

    func questionImage(singleChoice: Bool) throws -> Data {
        let question = try question(#","singleChoice":\#(singleChoice)"#)
        guard case .multipleChoice(let content) = question else {
            throw CocoaError(.coderInvalidValue)
        }
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: LiveQuizStub())
        return try image(of: VStack {
            MCQuestionView(question: .init(quizQuestionWithSolutionDTO: question, id: 1), questionWithAnswer: content)
        }
        .environment(viewModel as QuizViewModel)
        .environment(viewModel))
    }

    func image(of view: some View) throws -> Data {
        try XCTUnwrap(ImageRenderer(content: view.frame(width: 390)).uiImage?.pngData())
    }
}
