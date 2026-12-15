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
}
