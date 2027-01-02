//
//  QuizViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 16.07.26.
//

import Common
import Foundation
import SharedModels

@MainActor
@Observable
class QuizViewModel {
    var lastSubmissionResults: DataState<[DTO.SubmittedAnswerAfterEvaluation]> = .loading
    var lastSubmissionResult: DataState<DTO.SubmittedAnswerAfterEvaluation> = .loading

    var isReadOnly = false

    /// Whether the inputs of the current question reject changes.
    @MainActor var locksAnswerEditing: Bool { hasSubmitted }

    var hasSubmitted: Bool {
        if isReadOnly { return true }
        if case .done = lastSubmissionResult {
            return true
        } else if case .done = lastSubmissionResults {
            return true
        } else {
            return false
        }
    }

    func score(questionId: Int64?) -> Double? {
        if case .done(let answer) = lastSubmissionResult {
            return answer.score
        } else if case .done(let answers) = lastSubmissionResults {
            let answer = answers.first(where: {
                $0.question?.id == questionId
            })
            return answer?.score
        }
        return nil
    }

    /// The sum of the scores of all questions. Nil as long as the score of a question is unknown.
    func totalScore(questionIds: [Int64?]) -> Double? {
        let scores = questionIds.compactMap(score)
        guard !scores.isEmpty, scores.count == questionIds.count else { return nil }
        return scores.reduce(0, +)
    }

    /// How the server evaluated a short answer input, which also accepts similar texts and other letter cases. Nil without an evaluation.
    func isCorrect(questionId: Int64?, spotId: Int64) -> Bool? {
        let evaluated = lastSubmissionResult.value ?? lastSubmissionResults.value?.first { $0.question?.id == questionId }
        guard case .shortAnswer(let answer) = evaluated else { return nil }
        guard let text = answer.submittedTexts?.first(where: { $0.spot?.id == spotId }) else {
            // Empty inputs are not part of the submission.
            return false
        }
        return text.isCorrect
    }
}
