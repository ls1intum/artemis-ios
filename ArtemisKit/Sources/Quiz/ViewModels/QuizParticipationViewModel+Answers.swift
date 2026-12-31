import Common
import Foundation
import SharedModels

extension QuizParticipationViewModel {
    var questionCount: Int {
        switch participation.value {
        case .liveQuiz(let p): p.exercise?.quizQuestions?.count ?? 0
        case .afterQuizEnd(let p): p.exercise?.quizQuestions?.count ?? 0
        default: 0
        }
    }

    /// Whether the student can still submit. The answers of the last question are only there after it was opened.
    var canSubmit: Bool {
        answers.count >= questionCount && submissionSuccessful != true && !waitingForResults && !isSubmitting
    }

    var hasUnansweredQuestions: Bool {
        answers.count(where: \.isAnswered) < questionCount
    }

    func getAnswer(for questionId: Int64?) -> DTO.SubmittedAnswerFromLiveClient? {
        answers.first {
            switch $0 {
            case let .dragAndDrop(dnd):
                return dnd.quizQuestion?.id == questionId
            case let .shortAnswer(sa):
                return sa.quizQuestion?.id == questionId
            case let .multipleChoice(mc):
                return mc.quizQuestion?.id == questionId
            }
        }
    }

    /// Takes over the answers of the previous submission when the quiz is opened again.
    func resume(_ quiz: DTO.StudentQuizParticipationWithQuestions) {
        let submission = quiz.submissions?.last
        if let oldAnswers = submission?.submittedAnswers {
            answers = oldAnswers.map { $0.asAnswerFromLiveClient() }
        }
        if submission?.submitted == true || quiz.exercise?.quizBatches?.last?.ended == true {
            submissionSuccessful = true
            waitingForResults = true
        }
    }

    func showSolutions(of quiz: DTO.StudentQuizParticipationWithSolutions) {
        let submission = quiz.submissions?.last
        let submittedAnswers = submission?.submittedAnswers ?? []
        let isEvaluated = submission?.results?.contains { $0.score != nil } == true
        submissionSuccessful = true
        answers = submittedAnswers.map(\.reviewAnswer)
        guard isEvaluated || submittedAnswers.isEmpty else {
            // The server is still evaluating the answers and sends the result when it is done.
            waitingForResults = true
            startWaitingForSolutions()
            return
        }
        waitingForResults = false
        lastSubmissionResults = .done(response: submittedAnswers)
    }

    /// Whether an answer of the server describes an earlier state of a live quiz than the one that is shown. A failure must
    /// not replace the questions either, because they hold the input of the student.
    func isOutdated(_ answer: DataState<DTO.StudentQuizParticipation>) -> Bool {
        guard isLiveQuiz else { return false }
        switch participation.value {
        case .liveQuiz(let quiz) where quiz.exercise?.quizQuestions != nil:
            if case .afterQuizEnd = answer.value { return false }
            return true
        case .afterQuizEnd:
            // The evaluation can have arrived as a message, while this answer was still without it.
            if case .afterQuizEnd = answer.value { return hasSubmitted && !waitingForResults }
            return true
        default:
            return false
        }
    }

    var isWaitingForMessage: Bool {
        if case .beforeQuizStart = participation.value { return true }
        return isLiveQuiz && waitingForResults
    }

    func joinBatch(password: String? = nil) async {
        let response = await quizService.joinBatch(exerciseId: exercise.id, password: password)

        switch response {
        case .done(let response):
            // The batch can start before the subscription, so its state is loaded in any case.
            startWaitingForBatchStart(batchId: response.id)
            await startParticipation()
        case .failure:
            batchStartError = password == nil ? String(localized: .joinQuizFailed) : String(localized: .joinQuizWithPasswordFailed)
        default: break
        }
    }

    func saveAnswer(_ answer: DTO.SubmittedAnswerFromLiveClient) {
        if let existingIndex = answers.firstIndex(where: {
            switch ($0, answer) {
            case let (.dragAndDrop(dnd), .dragAndDrop(new)):
                return dnd.quizQuestion?.id == new.quizQuestion?.id
            case let (.shortAnswer(sa), .shortAnswer(new)):
                return sa.quizQuestion?.id == new.quizQuestion?.id
            case let (.multipleChoice(mc), .multipleChoice(new)):
                return mc.quizQuestion?.id == new.quizQuestion?.id
            default: return false
            }
        }) {
            if answers[existingIndex] != answer {
                savedResults = false
            }
            answers[existingIndex] = answer
        } else {
            savedResults = false
            answers.append(answer)
        }
    }

    func nextQuestion() {
        selectedQuestion = (selectedQuestion + 1) % questionCount
    }

    func previousQuestion() {
        selectedQuestion = (selectedQuestion - 1 + questionCount) % questionCount
    }
}

private extension DTO.SubmittedAnswerFromLiveClient {
    var isAnswered: Bool {
        switch self {
        case .multipleChoice(let answer):
            answer.selectedOptions?.isEmpty == false
        case .dragAndDrop(let answer):
            answer.mappings?.contains { $0.dragItem?.id != nil } == true
        case .shortAnswer(let answer):
            answer.submittedTexts?.contains { $0.text?.isEmpty == false } == true
        }
    }
}
