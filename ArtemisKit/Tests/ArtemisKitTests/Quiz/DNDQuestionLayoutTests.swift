import SharedModels
import SwiftUI
import XCTest
@testable import Quiz

@MainActor
final class DNDQuestionLayoutTests: XCTestCase {
    func testImageStaysInsideTheMarginsOfTheReview() throws {
        let json = #"{"id": 1, "type": "drag-and-drop", "title": "Lorem", "dropLocations": [], "dragItems": [], "correctMappings": []}"#
        let question = try JSONDecoder().decode(DTO.DragAndDropQuizQuestionWithSolution.self, from: Data(json.utf8))
        let viewModel = QuizViewModel()
        viewModel.isReadOnly = true
        let view = VStack {
            DNDQuestionView(question: .init(quizQuestionWithSolutionDTO: .dragAndDrop(question), id: question.id),
                            questionWithAnswer: question)
        }
        .padding(.horizontal, 40)
        .environment(viewModel)
        let host = UIHostingController(rootView: view)
        host.view.frame = CGRect(x: 0, y: 0, width: 400, height: 800)

        XCTAssertLessThanOrEqual(host.sizeThatFits(in: CGSize(width: 400, height: CGFloat.infinity)).width, 400)
    }
}
