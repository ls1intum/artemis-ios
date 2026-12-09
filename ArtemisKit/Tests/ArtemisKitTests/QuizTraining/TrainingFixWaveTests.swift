import SharedModels
import XCTest
@testable import Quiz

@MainActor
final class TrainingFixWaveTests: XCTestCase {
    func testMixedFirstPageCannotPresentOrSubmit() async throws {
        let service = TrainingStub(pages: [.init(questions: [try question(1), try question(2, rated: false)], hasNext: true)])
        let model = service.makeModel(courseId: 7)
        await model.loadQuestions()
        XCTAssertEqual(model.phase, .pageFailure)
        XCTAssertNil(model.currentQuestion)
        await model.submitAnswer(questionId: 1, isRated: true, answer: mcAnswer)
        XCTAssertEqual(service.submits, 0)
    }
    func testInconsistentSecondPageCannotAdvanceCursorAndCanRetry() async throws {
        let service = TrainingStub(pages: [
            .init(questions: [try question(1)], hasNext: true),
            .init(questions: [try question(2), try question(3, snapshot: [999])], hasNext: true),
            .init(questions: [try question(2)], hasNext: false)
        ])
        let model = service.makeModel(courseId: 7)
        await model.loadQuestions(); await model.skip()
        XCTAssertEqual(model.phase, .pageFailure)
        XCTAssertNil(model.currentQuestion)
        await model.retryPage()
        XCTAssertEqual(service.requests.suffix(2).map(\.page), [1, 1])
        XCTAssertEqual(model.currentQuestion?.id, 2)
    }
    func testSnapshotSetOrderMayChangeWithinAndBetweenPages() async throws {
        let service = TrainingStub(pages: [
            .init(questions: [try question(1, snapshot: [93, 91]), try question(2, snapshot: [91, 93])], hasNext: true),
            .init(questions: [try question(3, snapshot: [91, 93])], hasNext: false)
        ])
        let model = service.makeModel(courseId: 7)
        await model.loadQuestions()
        XCTAssertEqual(model.phase, .answering)
        await model.skip()
        XCTAssertEqual(model.currentQuestion?.id, 2)
        await model.skip()
        XCTAssertEqual(model.phase, .answering)
        XCTAssertEqual(model.currentQuestion?.id, 3)
        XCTAssertEqual(service.requests.last, .init(page: 1, isNewSession: false, questionIDs: [93, 91]),
                       "Continuation must retain the captured wire snapshot while comparison ignores Set serialization order")
    }

    func testHomogeneousChangedContinuationMetadataIsRejected() async throws {
        for changed in [try question(2, snapshot: [999]), try question(2, fresh: true), try question(2, rated: false)] {
            let service = TrainingStub(pages: [.init(questions: [try question(1)], hasNext: true), .init(questions: [changed], hasNext: false)])
            let model = service.makeModel(courseId: 7)
            await model.loadQuestions(); await model.skip()
            XCTAssertEqual(model.phase, .pageFailure)
            XCTAssertNil(model.currentQuestion)
        }
    }
    func testEvaluatedQuestionSupersedesFetchedSolutionsForAllNativeTypes() throws {
        for type in ["multiple-choice", "drag-and-drop", "short-answer"] {
            let fetched = try JSONDecoder().decode(DTO.QuizQuestionTraining.self, from: Data("""
            {"id":1,"isRated":true,"quizQuestionWithSolutionDTO":{"id":1,"type":"\(type)","explanation":"old",
            "answerOptions":[{"id":2,"isCorrect":false}],"correctMappings":[]}}
            """.utf8))
            let evaluated = try JSONDecoder().decode(DTO.SubmittedAnswerAfterEvaluation.self, from: Data("""
            {"type":"\(type)","quizQuestion":{"id":1,"type":"\(type)","explanation":"current",
            "answerOptions":[{"id":2,"isCorrect":true}],"correctMappings":[{"dragItem":{"id":8},"dropLocation":{"id":9},"spot":{"id":913},"solution":{"text":"updated"}}]}}
            """.utf8))
            let presentation = TrainingQuestionPresentation(question: fetched, evaluation: evaluated, draft: nil)
            XCTAssertEqual(QuizReviewQuestionContent(presentation.question.quizQuestionWithSolutionDTO).explanation, "current")
            switch presentation.question.quizQuestionWithSolutionDTO {
            case .multipleChoice(let question): XCTAssertEqual(question.answerOptions?.first?.isCorrect, true)
            case .dragAndDrop(let question): XCTAssertEqual(question.correctMappings?.first?.dragItem?.id, 8)
            case .shortAnswer(let question): XCTAssertEqual(question.correctMappings?.first?.solution?.text, "updated")
            }
        }
    }
    func testMissingEvaluatedQuestionNeverReusesOldGradingAndKeepsFrozenAnswer() throws {
        let fetched = try question(1)
        let evaluation = try JSONDecoder().decode(DTO.SubmittedAnswerAfterEvaluation.self, from: Data(#"{"type":"multiple-choice","scoreInPoints":0}"#.utf8))
        let presentation = TrainingQuestionPresentation(question: fetched, evaluation: evaluation, draft: mcAnswer)
        XCTAssertNil(QuizReviewQuestionContent(presentation.question.quizQuestionWithSolutionDTO).explanation)
        guard case .multipleChoice(let answer) = presentation.answer else { XCTFail("Frozen selection missing"); return }
        XCTAssertEqual(answer.selectedOptions?.first?.id, 2)
    }
    private var mcAnswer: DTO.SubmittedAnswerFromLiveClient {
        .multipleChoice(.init(quizQuestion: .init(id: 1), selectedOptions: [.init(id: 2)], _type: .multipleChoice))
    }
    private func question(_ id: Int, rated: Bool = true, snapshot: [Int] = [91], fresh: Bool = false) throws -> DTO.QuizQuestionTraining {
        let ids = snapshot.map(String.init).joined(separator: ",")
        return try JSONDecoder().decode(DTO.QuizQuestionTraining.self, from: Data("""
        {"id":\(id),"isRated":\(rated),"isNewSession":\(fresh),"questionIds":[\(ids)],
        "quizQuestionWithSolutionDTO":{"id":\(id),"type":"multiple-choice","explanation":"old","answerOptions":[{"id":2,"isCorrect":true}]}}
        """.utf8))
    }
}
