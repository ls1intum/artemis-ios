import Common
import Foundation
import RswiftResources
import SharedModels
import UserStore

struct TrainingPageRequest: Equatable {
    static let size = 10

    var page = 0
    var isNewSession = true
    var questionIDs: [Int64] = []
}

struct TrainingPage {
    let questions: [DTO.QuizQuestionTraining]
    let hasNext: Bool
}

enum TrainingPhase: Equatable {
    case idle, loading, answering, submitting, evaluated, uncertain, pageFailure
    case unratedConfirmation, revisionRequired, summary, accessLost, empty
}

enum TrainingError: Error, LocalizedError {
    case missingPagingHeader
    case contract

    var errorDescription: String? {
        switch self {
        case .missingPagingHeader, .contract: R.string.localizable.trainingContractError()
        }
    }
}

/// The signed-in account and server a training session belongs to.
/// A session ends when either changes, because its answers must not be sent as someone else.
struct TrainingSessionIdentity: Equatable {
    let baseURL: URL
    let login: String

    @MainActor
    static func current(userSession: UserSession = UserSessionFactory.shared) -> Self? {
        // user.login survives a login that is not remembered, username does not.
        guard userSession.isLoggedIn,
              let baseURL = userSession.institution?.baseURL,
              let login = userSession.user?.login ?? userSession.username,
              !login.isEmpty else { return nil }
        return Self(baseURL: baseURL, login: login)
    }
}

/// The answering projection physically removes grading data before handing it to native bodies.
enum TrainingProjection {
    static func answering(_ original: DTO.QuizQuestionTraining) -> DTO.QuizQuestionTraining {
        var question = original
        switch original.quizQuestionWithSolutionDTO {
        case .multipleChoice(var value):
            value.explanation = nil
            value.answerOptions = value.answerOptions?.map { original in
                var option = original; option.isCorrect = nil; option.explanation = nil; return option
            }
            question.quizQuestionWithSolutionDTO = .multipleChoice(value)
        case .dragAndDrop(var value):
            value.explanation = nil; value.correctMappings = nil
            question.quizQuestionWithSolutionDTO = .dragAndDrop(value)
        case .shortAnswer(var value):
            value.explanation = nil; value.correctMappings = nil; value.solutions = nil
            question.quizQuestionWithSolutionDTO = .shortAnswer(value)
        }
        return question
    }

    static func canAnswer(_ question: DTO.QuizQuestionTraining) -> Bool {
        switch question.quizQuestionWithSolutionDTO {
        case .multipleChoice(let value):
            guard let options = value.answerOptions, !options.isEmpty else { return false }
            return options.allSatisfy { $0.id != nil }
        case .dragAndDrop(let value):
            guard let locations = value.dropLocations, !locations.isEmpty, let items = value.dragItems, !items.isEmpty else { return false }
            return items.allSatisfy { $0.id != nil } && locations.allSatisfy(isInsideImage)
        case .shortAnswer(let value):
            let presentation = ShortAnswerReviewPresentation(question: value, answer: nil)
            let answers = presentation.segments.compactMap { segment -> ShortAnswerReviewPresentation.Answer? in
                guard case .answer(let answer) = segment else { return nil }
                return answer
            }
            return !answers.isEmpty && answers.allSatisfy { $0.spotID != nil }
        }
    }

    /// Drop locations are positioned in a 200 by 200 coordinate space.
    private static func isInsideImage(_ location: DTO.DropLocation) -> Bool {
        guard location.id != nil, let x = location.posX, let y = location.posY,
              let width = location.width, let height = location.height else { return false }
        return [x, y, width, height].allSatisfy(\.isFinite) && x >= 0 && y >= 0 && width > 0 && height > 0
            && x + width <= 200 && y + height <= 200
    }

    static func matches(_ question: DTO.QuizQuestionWithSolution, evaluation: DTO.SubmittedAnswerAfterEvaluation) -> Bool {
        switch (question, evaluation) {
        case (.multipleChoice, .multipleChoice), (.dragAndDrop, .dragAndDrop), (.shortAnswer, .shortAnswer): true
        default: false
        }
    }

    static func points(_ result: DTO.SubmittedAnswerAfterEvaluation) -> Double? {
        switch result {
        case .multipleChoice(let value): value.scoreInPoints
        case .dragAndDrop(let value): value.scoreInPoints
        case .shortAnswer(let value): value.scoreInPoints
        }
    }

    static func id(_ question: DTO.QuizQuestionWithSolution) -> Int64? {
        switch question {
        case .multipleChoice(let value): value.id
        case .dragAndDrop(let value): value.id
        case .shortAnswer(let value): value.id
        }
    }
}
