import SharedModels
import SwiftUI
import XCTest
@testable import Quiz

/// The explanation of an answer option may contain Markdown.
@MainActor
final class MCQuestionExplanationTests: XCTestCase {
    func testExplanationRendersMarkdown() throws {
        // Both notations are bold in Markdown, so they look the same only if the view does not show the markers.
        XCTAssertEqual(try image(explanation: "Take **this** one"), try image(explanation: "Take __this__ one"))
        XCTAssertNotEqual(try image(explanation: "Take **this** one"), try image(explanation: "Take this one"))
    }

    private func image(explanation: String) throws -> Data {
        let json = """
        {"id":1,"isRated":true,"isNewSession":false,"questionIds":[],"quizQuestionWithSolutionDTO":{"id":1,"type":"multiple-choice",
        "title":"Question","points":1,"answerOptions":[{"id":2,"text":"Option","isCorrect":true,"explanation":"\(explanation)"}]}}
        """
        let question = try JSONDecoder().decode(DTO.QuizQuestionTraining.self, from: Data(json.utf8))
        guard case .multipleChoice(let questionWithAnswer) = question.quizQuestionWithSolutionDTO else {
            throw CocoaError(.coderInvalidValue)
        }
        let viewModel = QuizViewModel()
        viewModel.isReadOnly = true
        let view = VStack { MCQuestionView(question: question, questionWithAnswer: questionWithAnswer) }
            .environment(viewModel)
            .frame(width: 390)
        return try XCTUnwrap(ImageRenderer(content: view).uiImage?.pngData())
    }
}
