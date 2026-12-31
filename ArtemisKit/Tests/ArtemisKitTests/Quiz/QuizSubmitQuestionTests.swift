import Common
import Foundation
import SharedModels
import XCTest
@testable import Quiz

/// The question before submitting tells about questions without an answer, and closes when the quiz ends.
@MainActor
final class QuizSubmitQuestionTests: XCTestCase {
    private func makeModel(questions: Int) throws -> QuizParticipationViewModel {
        let model = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: LiveQuizStub(),
                                               subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { AsyncStream { $0.finish() } })
        let list = (1...questions).map { #"{"type":"multiple-choice","id":\#($0),"answerOptions":[]}"# }.joined(separator: ",")
        let json = #"{"quizQuestionsType":"live-quiz","exercise":{"id":5,"quizQuestions":[\#(list)]}}"#
        model.participation = .done(response: try JSONDecoder().decode(DTO.StudentQuizParticipation.self, from: Data(json.utf8)))
        XCTAssertEqual(model.questionCount, questions)
        return model
    }

    private func choice(_ question: Int64, options: [Int64]) -> DTO.SubmittedAnswerFromLiveClient {
        .multipleChoice(.init(quizQuestion: .init(id: question), selectedOptions: options.map { .init(id: $0) }, _type: .multipleChoice))
    }

    func testAnOpenedQuestionWithoutAnswerCountsAsUnanswered() throws {
        let model = try makeModel(questions: 2)
        model.answers = [choice(1, options: [4]), choice(2, options: [])]
        XCTAssertTrue(model.hasUnansweredQuestions)

        model.saveAnswer(choice(2, options: [7]))
        XCTAssertFalse(model.hasUnansweredQuestions)
    }

    func testEmptyDragAndDropAndShortAnswersCountAsUnanswered() throws {
        let model = try makeModel(questions: 2)
        model.answers = [
            .dragAndDrop(.init(quizQuestion: .init(id: 1), mappings: [.init(dragItem: nil, dropLocation: .init(id: 3))], _type: .dragAndDrop)),
            .shortAnswer(.init(quizQuestion: .init(id: 2), submittedTexts: [.init(text: "", spot: .init(id: 4))], _type: .shortAnswer))
        ]
        XCTAssertTrue(model.hasUnansweredQuestions)

        model.answers = [
            .dragAndDrop(.init(quizQuestion: .init(id: 1), mappings: [.init(dragItem: .init(id: 9), dropLocation: .init(id: 3))], _type: .dragAndDrop)),
            .shortAnswer(.init(quizQuestion: .init(id: 2), submittedTexts: [.init(text: "Lorem", spot: .init(id: 4))], _type: .shortAnswer))
        ]
        XCTAssertFalse(model.hasUnansweredQuestions)
    }

    func testNothingCanBeSubmittedAfterTheEnd() throws {
        let model = try makeModel(questions: 1)
        XCTAssertFalse(model.canSubmit)
        model.answers = [choice(1, options: [])]
        XCTAssertTrue(model.canSubmit)

        model.waitingForResults = true

        XCTAssertFalse(model.canSubmit)
    }

    func testAPracticeQuizIsOnlySubmittedOnce() async throws {
        var exercise = QuizExercise(id: 5)
        exercise.quizEnded = true
        exercise.dueDate = .distantPast
        let service = LiveQuizStub()
        service.holdsRequests = true
        let model = QuizParticipationViewModel(exercise: exercise, courseId: 3, quizService: service,
                                               subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { AsyncStream { $0.finish() } })
        XCTAssertFalse(model.isLiveQuiz)
        XCTAssertTrue(model.canSubmit)

        // The time is over while the question is open, and the student confirms it while the answers are sent.
        let automatic = Task { await model.submit() }
        await waitUntil("The answers are sent") { service.practiceSubmissionCount == 1 }
        XCTAssertFalse(model.canSubmit)
        await model.submit()
        XCTAssertEqual(service.practiceSubmissionCount, 1)

        service.release()
        await automatic.value
        XCTAssertFalse(model.isSubmitting)
    }

    func testAPracticeQuizIsNotSubmittedAgainAfterItsResult() async {
        var exercise = QuizExercise(id: 5)
        exercise.quizEnded = true
        exercise.dueDate = .distantPast
        let service = LiveQuizStub()
        service.practiceResult = .done(response: .init(value1: .init(), value2: .init()))
        let model = QuizParticipationViewModel(exercise: exercise, courseId: 3, quizService: service,
                                               subscribe: { _ in AsyncStream { $0.finish() } }, connectionStates: { AsyncStream { $0.finish() } })

        await model.submit()
        await model.submit()

        XCTAssertEqual(service.practiceSubmissionCount, 1)
    }

    func testSampleSolutionPlacesEachItemOnce() throws {
        // The first location accepts both items, the second one only the item that comes first in the list.
        let json = #"[{"dragItem":{"id":1},"dropLocation":{"id":10}},{"dragItem":{"id":2},"dropLocation":{"id":10}},"#
            + #"{"dragItem":{"id":1},"dropLocation":{"id":11}}]"#
        let mappings = try JSONDecoder().decode([DTO.DragAndDropMapping].self, from: Data(json.utf8))
        let locations = try JSONDecoder().decode([DTO.DropLocation].self, from: Data(#"[{"id":10},{"id":11},{"id":12}]"#.utf8))

        let solution = QuizDropEvaluation.sampleSolution(locations: locations, correctMappings: mappings)

        XCTAssertEqual(solution?.map(\.dropLocation?.id), [10, 11, 12])
        XCTAssertEqual(solution?.map(\.dragItem?.id), [2, 1, nil])
        XCTAssertNil(QuizDropEvaluation.sampleSolution(locations: locations, correctMappings: nil))
        XCTAssertNil(QuizDropEvaluation.sampleSolution(locations: locations, correctMappings: []))
    }
}
