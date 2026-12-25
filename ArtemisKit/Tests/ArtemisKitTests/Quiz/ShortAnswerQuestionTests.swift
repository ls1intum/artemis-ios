import Common
import SharedModels
import SwiftUI
import XCTest
@testable import Quiz

@MainActor
final class ShortAnswerQuestionTests: XCTestCase {
    private let json = """
    {"id":7,"type":"short-answer","text":"[-spot 1][-spot 2] and [-spot 3]",
    "spots":[{"id":71,"spotNr":1},{"id":72,"spotNr":2},{"id":73,"spotNr":3}]}
    """

    func testLiveAnswersNameTheServerIdsOfTheirInputs() async throws {
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: TrainingStub(pages: []))
        let window = try show(viewModel)
        defer { window.isHidden = true }

        let fields = try await textFields(in: window, count: 3)
        XCTAssertEqual(fields.map(\.placeholder), ["Input 1", "Input 2", "Input 3"])
        type("first", into: fields[0])
        await waitUntil("The answer is saved") { Self.texts(of: viewModel).first?.text == "first" }

        XCTAssertEqual(Self.texts(of: viewModel).map(\.spot?.id), [71, 72, 73])
    }

    func testInputStopsAtTheLimitOfTheServer() async throws {
        let viewModel = QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: TrainingStub(pages: []))
        let window = try show(viewModel)
        defer { window.isHidden = true }

        let fields = try await textFields(in: window, count: 3)
        type(String(repeating: "a", count: 300), into: fields[0])
        await waitUntil("The answer is saved") { Self.texts(of: viewModel).first?.text?.isEmpty == false }

        XCTAssertEqual(Self.texts(of: viewModel).first?.text?.count, 255)
    }

    func testCorrectnessComesFromTheServer() throws {
        let viewModel = QuizViewModel()
        XCTAssertNil(viewModel.isCorrect(questionId: 7, spotId: 71))
        let evaluated = try JSONDecoder().decode(DTO.SubmittedAnswerAfterEvaluation.self, from: Data("""
        {"type":"short-answer","quizQuestion":\(json),
        "submittedTexts":[{"text":"PARIS","isCorrect":true,"spot":{"id":71}},{"text":"Rome","isCorrect":false,"spot":{"id":72}}]}
        """.utf8))

        viewModel.lastSubmissionResults = .done(response: [evaluated])

        XCTAssertTrue(try XCTUnwrap(viewModel.isCorrect(questionId: 7, spotId: 71)))
        XCTAssertFalse(try XCTUnwrap(viewModel.isCorrect(questionId: 7, spotId: 72)))
        XCTAssertFalse(try XCTUnwrap(viewModel.isCorrect(questionId: 7, spotId: 73)), "An empty input is not part of the submission")
        XCTAssertNil(viewModel.isCorrect(questionId: 8, spotId: 71))
    }
}

private extension ShortAnswerQuestionTests {
    func show(_ viewModel: QuizParticipationViewModel) throws -> UIWindow {
        let question = try JSONDecoder().decode(DTO.ShortAnswerQuizQuestionWithSolution.self, from: Data(json.utf8))
        let view = NavigationStack {
            ScrollView {
                ShortAnswerQuestionView(question: .init(quizQuestionWithSolutionDTO: .shortAnswer(question), id: question.id),
                                        questionWithSolution: question)
            }
        }
        .environment(viewModel as QuizViewModel)
        .environment(viewModel)
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        return window
    }

    func type(_ text: String, into field: UITextField) {
        field.text = text
        field.sendActions(for: .editingChanged)
    }

    static func texts(of viewModel: QuizParticipationViewModel) -> [DTO.ShortAnswerSubmittedTextFromLiveClient] {
        guard case .shortAnswer(let answer) = viewModel.getAnswer(for: 7) else { return [] }
        return answer.submittedTexts ?? []
    }

    func textFields(in root: UIView, count: Int) async throws -> [UITextField] {
        for _ in 0..<50 {
            root.layoutIfNeeded()
            let fields = descendants(of: root)
            if fields.count == count { return fields }
            try await Task.sleep(for: .milliseconds(20))
        }
        let fields = descendants(of: root)
        XCTAssertEqual(fields.count, count, "The input fields are not shown")
        return try XCTUnwrap(fields.count == count ? fields : nil)
    }

    func descendants(of view: UIView) -> [UITextField] {
        (view as? UITextField).map { [$0] } ?? view.subviews.flatMap { descendants(of: $0) }
    }
}
