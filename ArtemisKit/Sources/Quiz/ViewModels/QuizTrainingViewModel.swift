//
//  QuizTrainingViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import Common
import Foundation
import SharedModels

@Observable
class QuizTrainingViewModel: QuizViewModel {
    let courseId: Int
    private let quizService: QuizService

    var questions: DataState<[DTO.QuizQuestionTraining]> = .loading

    var currentScore: (reached: Double, total: Double)? {
        let total = switch questions.value?.first?.quizQuestionWithSolutionDTO {
        case .dragAndDrop(let question): question.points
        case .multipleChoice(let question): question.points
        case .shortAnswer(let question): question.points
        default: 0.0
        }
        let reached: Double? = switch lastSubmissionResult.value {
        case .dragAndDrop(let result): result.scoreInPoints
        case .multipleChoice(let result): result.scoreInPoints
        case .shortAnswer(let result): result.scoreInPoints
        case .none: nil
        }
        if let reached, let total {
            return (reached, total)
        }
        return nil
    }

    init(courseId: Int, quizService: QuizService = QuizServiceFactory.shared) {
        self.courseId = courseId
        self.quizService = quizService
    }

    func loadQuestions() async {
        questions = await quizService.loadTrainingQuestions(courseId: courseId)
    }

    func goToNextQuestion() {
        questions.value?.removeFirst()
        lastSubmissionResult = .loading
    }

    func submitAnswer(questionId: Int64, isRated: Bool, answer: DTO.SubmittedAnswerFromLiveClient) async {
        lastSubmissionResult = await quizService.submitTrainingAnswer(
            courseId: courseId, questionId: questionId, isRated: isRated, answer: answer)
    }
}
