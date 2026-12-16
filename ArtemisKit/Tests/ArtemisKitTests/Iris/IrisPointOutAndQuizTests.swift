import Common
import Foundation
import Navigation
import XCTest
@testable import Iris

@MainActor
final class IrisPointOutAndQuizTests: XCTestCase {
    // MARK: Point-out markers

    func testCommandMessageDecodesToAPointOutMarker() throws {
        let message = try decode(commandMessage(parameters: #"{"lectureUnitId": 42, "page": 3, "lectureUnitName": "Intro", "lectureId": 7}"#))

        XCTAssertEqual(message.sender, .command)
        let pointOut = try XCTUnwrap(pointOuts(of: message).first)
        XCTAssertEqual(pointOut.lectureUnitId, 42)
        XCTAssertEqual(pointOut.lectureId, 7)
        XCTAssertEqual(pointOut.lectureUnitName, "Intro")
        XCTAssertEqual(pointOut.position, .page(3))
        XCTAssertEqual(message.displayItems.count, 1)
    }

    func testPointOutLabelsTheNumberPrintedOnTheSlideButNavigatesByThePage() throws {
        let message = try decode(commandMessage(parameters: #"{"lectureUnitId": 42, "page": 3, "displayPage": 5, "lectureId": 7}"#))

        let pointOut = try XCTUnwrap(pointOuts(of: message).first)
        XCTAssertEqual(pointOut.labelledPosition, .page(5))
        XCTAssertEqual(pointOut.mediaTarget, LectureMediaTarget(unitId: 42, originalSlideNumber: 3))
    }

    func testPointOutOfAVideoOpensTheUnitWithoutASlide() throws {
        let message = try decode(commandMessage(parameters: #"{"lectureUnitId": 42, "timestamp": 150.5, "lectureId": 7}"#))

        let pointOut = try XCTUnwrap(pointOuts(of: message).first)
        XCTAssertEqual(pointOut.labelledPosition, .timestamp(150.5))
        XCTAssertEqual(pointOut.mediaTarget, LectureMediaTarget(unitId: 42))
    }

    func testPointOutOfPageAndTimestampNamesBoth() throws {
        let message = try decode(commandMessage(parameters: #"{"lectureUnitId": 42, "page": 2, "timestamp": 10, "materialType": "video", "materialVersion": 3}"#))

        XCTAssertEqual(try XCTUnwrap(pointOuts(of: message).first).labelledPosition, .pageAndTimestamp(page: 2, timestamp: 10))
    }

    func testPointOutWithoutLectureStillDecodesForALabel() throws {
        let message = try decode(commandMessage(parameters: #"{"lectureUnitId": 42, "page": 1}"#))

        XCTAssertNil(try XCTUnwrap(pointOuts(of: message).first).lectureId)
    }

    func testPointOutParametersThatDoNotHoldUpAreNoMarker() throws {
        let invalid = [
            #"{"page": 3}"#,
            #"{"lectureUnitId": 0, "page": 3}"#,
            #"{"lectureUnitId": 42}"#,
            #"{"lectureUnitId": 42, "page": 0}"#,
            #"{"lectureUnitId": 42, "timestamp": -1}"#,
            #"{"lectureUnitId": 42, "page": "three"}"#
        ]
        for parameters in invalid {
            let message = try decode(commandMessage(parameters: parameters))

            XCTAssertEqual(message.sender, .command, parameters)
            XCTAssertEqual(message.displayItems, [], parameters)
        }
    }

    func testCommandOfAnotherTypeHasNothingToShow() throws {
        let message = try decode(#"""
        {"id": 5, "sender": "COMMAND", "content": [
            {"id": 50, "type": "json", "attributes": {"type": "playVideo", "parameters": {"lectureUnitId": 42, "page": 3}}}
        ]}
        """#)

        XCTAssertEqual(message.displayItems, [])
    }

    func testPointOutOnlyRendersInACommandMessage() throws {
        let message = try decode(#"""
        {"id": 5, "sender": "LLM", "content": [
            {"id": 50, "type": "json", "attributes": {"type": "pointOut", "parameters": {"lectureUnitId": 42, "page": 3}}}
        ]}
        """#)

        XCTAssertEqual(message.displayItems, [])
    }

    func testMarkerBetweenQuestionAndAnswerKeepsTheWaitForTheAnswer() async throws {
        let service = IrisChatHttpServiceStub(messages: [try decode(userMessage(id: 1)),
                                                         try decode(commandMessage(parameters: #"{"lectureUnitId": 42, "page": 3}"#))])
        let viewModel = IrisChatViewModel(sessionPath: IrisSessionPath(sessionId: 11, coursePath: CoursePath(id: 1)),
                                          session: nil, httpService: service)
        await viewModel.loadMessages()
        XCTAssertTrue(viewModel.isAwaitingResponse)

        service.messages = .done(response: [try decode(userMessage(id: 1)),
                                            try decode(commandMessage(parameters: #"{"lectureUnitId": 42, "page": 3}"#)),
                                            try decode(textMessage(id: 3))])
        await viewModel.refreshMessages()

        XCTAssertFalse(viewModel.isAwaitingResponse)
    }

    // MARK: Quizzes

    func testSingleQuestionQuizDecodesWithItsOptions() throws {
        let message = try decode(quizMessage(attributes: mcq(question: "Which one?", options: ["First", "Second", "Third"])))

        let quiz = try XCTUnwrap(quizzes(of: message).first)
        XCTAssertEqual(quiz.questions.map(\.question), ["Which one?"])
        XCTAssertEqual(quiz.questions.map(\.options), [["First", "Second", "Third"]])
        XCTAssertEqual(quiz.questions.first?.labelledOptions.map(\.label), ["A", "B", "C"])
        XCTAssertEqual(quiz.questions.first?.labelledOptions.map(\.text), ["First", "Second", "Third"])
    }

    func testQuizSetKeepsEveryValidQuestionInOrder() throws {
        let attributes = #"""
        {"type": "mcq-set", "questions": [
            \#(mcq(question: "One?", options: ["a", "b"], type: nil)),
            {"question": "", "options": [{"text": "a", "correct": true}, {"text": "b", "correct": false}], "explanation": "x"},
            {"question": "No options", "options": [], "explanation": "x"},
            \#(mcq(question: "Two?", options: ["c", "d"], type: nil))
        ]}
        """#
        let message = try decode(quizMessage(attributes: attributes))

        XCTAssertEqual(try XCTUnwrap(quizzes(of: message).first).questions.map(\.question), ["One?", "Two?"])
    }

    func testQuizWithoutAValidQuestionHasNothingToShow() throws {
        let invalid = [
            mcq(question: "Only one option", options: ["a"]),
            mcq(question: "Blank option", options: ["a", " "]),
            #"{"type": "mcq", "question": "No options"}"#,
            #"{"type": "mcq-set", "questions": []}"#,
            #"{"type": "mcq-set"}"#
        ]
        for attributes in invalid {
            let message = try decode(quizMessage(attributes: attributes))

            XCTAssertEqual(message.sender, .llm, attributes)
            XCTAssertEqual(message.displayItems, [], attributes)
        }
    }

    func testQuizBesideTheTextOfTheAnswerShowsBoth() throws {
        let message = try decode(#"""
        {"id": 5, "sender": "LLM", "content": [
            {"id": 50, "type": "text", "textContent": "Try this."},
            {"id": 51, "type": "json", "attributes": \#(mcq(question: "Which one?", options: ["a", "b"]))}
        ]}
        """#)

        let items = message.displayItems
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first?.content, .text("Try this."))
        guard case .quiz? = items.last?.content else {
            XCTFail("The quiz is missing")
            return
        }
    }

    // MARK: Tolerance

    func testUnknownJsonTypeKeepsTheTextOfTheAnswer() throws {
        let message = try decode(#"""
        {"id": 5, "sender": "LLM", "content": [
            {"id": 50, "type": "text", "textContent": "Answer"},
            {"id": 51, "type": "json", "attributes": {"type": "somethingNew", "payload": [1, 2]}}
        ]}
        """#)

        XCTAssertEqual(message.displayItems.map(\.content), [.text("Answer")])
    }

    func testUnknownJsonTypeWithoutTextHasNothingToShow() throws {
        let message = try decode(#"{"id": 5, "sender": "LLM", "content": [{"id": 51, "type": "json", "attributes": {"type": "somethingNew"}}]}"#)

        XCTAssertEqual(message.displayItems, [])
    }

    func testAnswerWithoutTextHasNothingToShow() throws {
        XCTAssertEqual(try decode(#"{"id": 5, "sender": "LLM", "content": [{"id": 50, "type": "text", "textContent": "  \n"}]}"#).displayItems, [])
        XCTAssertEqual(try decode(#"{"id": 5, "sender": "LLM", "content": []}"#).displayItems, [])
    }

    func testTextOfTheStudentAndOfIrisIsShown() throws {
        XCTAssertEqual(try decode(userMessage(id: 1)).displayItems.map(\.content), [.text("Question")])
        XCTAssertEqual(try decode(textMessage(id: 2)).displayItems.map(\.content), [.text("Answer")])
    }

    func testSolutionOfferStaysBesideTheText() throws {
        let message = try decode(#"""
        {"id": 5, "sender": "LLM", "content": [
            {"id": 50, "type": "text", "textContent": "Answer"},
            {"id": 51, "type": "json", "attributes": {"type": "solution-offer", "choices": ["TRY_MYSELF"]}}
        ]}
        """#)

        let items = message.displayItems
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first?.content, .text("Answer"))
        guard case .solutionOffer? = items.last?.content else {
            XCTFail("The offer is missing")
            return
        }
    }

    // MARK: Helpers

    private func pointOuts(of message: IrisMessageResponseDTO) -> [IrisPointOut] {
        message.displayItems.compactMap {
            if case .pointOut(let pointOut) = $0.content { pointOut } else { nil }
        }
    }

    private func quizzes(of message: IrisMessageResponseDTO) -> [IrisQuiz] {
        message.displayItems.compactMap {
            if case .quiz(let quiz) = $0.content { quiz } else { nil }
        }
    }

    private func commandMessage(parameters: String) -> String {
        #"""
        {"id": 2, "sender": "COMMAND", "content": [
            {"id": 20, "type": "json", "attributes": {"type": "pointOut", "parameters": \#(parameters)}}
        ]}
        """#
    }

    private func quizMessage(attributes: String) -> String {
        #"{"id": 5, "sender": "LLM", "content": [{"id": 50, "type": "json", "attributes": \#(attributes)}]}"#
    }

    private func mcq(question: String, options: [String], type: String? = "mcq") -> String {
        let optionList = options.map { #"{"text": "\#($0)", "correct": false}"# }.joined(separator: ", ")
        let typeField = type.map { #""type": "\#($0)", "# } ?? ""
        return #"{\#(typeField)"question": "\#(question)", "options": [\#(optionList)], "explanation": "Because."}"#
    }

    private func userMessage(id: Int) -> String {
        #"{"id": \#(id), "sender": "USER", "content": [{"id": \#(id * 10), "type": "text", "textContent": "Question"}]}"#
    }

    private func textMessage(id: Int) -> String {
        #"{"id": \#(id), "sender": "LLM", "content": [{"id": \#(id * 10), "type": "text", "textContent": "Answer"}]}"#
    }

    private func decode(_ json: String) throws -> IrisMessageResponseDTO {
        try JSONDecoder().decode(IrisMessageResponseDTO.self, from: Data(json.utf8))
    }
}
