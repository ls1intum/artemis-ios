//
//  QuizTrainingViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import Common
import Foundation
import RswiftResources
import SharedModels

/// One course-owned, memory-only training session. View appearances never replay answer writes.
@Observable
@MainActor
class QuizTrainingViewModel: QuizViewModel {
    let courseId: Int
    let scorePrecision: Int
    private let quizService: QuizService
    private let currentIdentity: @MainActor () -> TrainingSessionIdentity?
    private let capturedIdentity: TrainingSessionIdentity?

    private(set) var phase: TrainingPhase = .idle
    private(set) var confirmedCount = 0
    private(set) var ratedCount = 0
    private(set) var progressRevision = 0
    private(set) var questions: [DTO.QuizQuestionTraining] = []
    private(set) var draft: DTO.SubmittedAnswerFromLiveClient?

    private var cursor = TrainingCursor()
    private var seen: Set<Int64> = []
    private var hasNext = false
    private var summaryAt = QuizTrainingViewModel.summaryInterval
    private var lastPresentedRated: Bool?
    private var generation = UUID()
    private var frozenSubmission: FrozenSubmission?

    private static let summaryInterval = 10

    var currentQuestion: DTO.QuizQuestionTraining? { questions.first }
    var presentation: TrainingQuestionPresentation? {
        currentQuestion.map { TrainingQuestionPresentation(question: $0, evaluation: lastSubmissionResult.value, draft: draft) }
    }
    var inputsLocked: Bool { phase != .answering }
    var hasActiveSession: Bool { phase != .idle && phase != .accessLost }
    var isSessionCurrent: Bool { capturedIdentity != nil && currentIdentity() == capturedIdentity }
    override var locksAnswerEditing: Bool { hasSubmitted || inputsLocked }

    /// The mode of the question on screen and the number of confirmed answers, for the navigation bar.
    /// The other phases show a status screen that explains itself.
    var navigationSubtitle: String? {
        guard [.answering, .submitting, .evaluated, .uncertain].contains(phase), let question = currentQuestion else { return nil }
        return question.isRated == true
            ? R.string.localizable.trainingSubtitleRated(confirmedCount)
            : R.string.localizable.trainingSubtitlePractice(confirmedCount)
    }

    var currentScore: (reached: Double, total: Double)? {
        guard let question = presentation?.question, let result = lastSubmissionResult.value,
              let reached = TrainingProjection.points(result) else { return nil }
        let total: Double? = switch question.quizQuestionWithSolutionDTO {
        case .multipleChoice(let value): value.points
        case .dragAndDrop(let value): value.points
        case .shortAnswer(let value): value.points
        }
        guard let total, total.isFinite, reached.isFinite else { return nil }
        return (reached, total)
    }

    init(courseId: Int,
         scorePrecision: Int = 1,
         quizService: QuizService = QuizServiceFactory.shared,
         currentIdentity: @escaping @MainActor () -> TrainingSessionIdentity? = { TrainingSessionIdentity.current() }) {
        self.courseId = courseId
        self.scorePrecision = min(10, max(0, scorePrecision))
        self.quizService = quizService
        self.currentIdentity = currentIdentity
        self.capturedIdentity = currentIdentity()
    }

    func formattedPoints(_ points: Double) -> String {
        points.formatted(.number.precision(.fractionLength(0...scorePrecision)))
    }

    /// Ends the session when the account or server changed since it started.
    func validateSession() {
        guard !isSessionCurrent else { return }
        loseAccess()
    }

    func loseAccess() {
        resetQuestion()
        questions = []
        lastSubmissionResults = .loading
        generation = UUID()
        phase = .accessLost
    }

    func updateDraft(_ answer: DTO.SubmittedAnswerFromLiveClient) {
        guard phase == .answering, isSessionCurrent else { return }
        draft = answer
    }

    func loadQuestions() async {
        validateSession()
        guard phase == .idle else { return }
        await fetchPage()
    }

    func retryPage() async {
        guard phase == .pageFailure else { return }
        await fetchPage()
    }

    func acceptUnratedPractice() {
        guard phase == .unratedConfirmation else { return }
        lastPresentedRated = false
        phase = .answering
    }

    func advance() async {
        guard phase == .evaluated else { return }
        removeCurrent()
        if confirmedCount >= summaryAt {
            phase = .summary
            return
        }
        await nextQuestion()
    }

    func skip() async {
        guard phase == .answering else { return }
        removeCurrent()
        await nextQuestion()
    }

    func continueTraining() async {
        guard phase == .summary else { return }
        summaryAt = confirmedCount + Self.summaryInterval
        if questions.isEmpty, !hasNext { resetCursor() }
        await nextQuestion()
    }

    func startFreshRevision() async {
        guard phase == .revisionRequired || phase == .empty else { return }
        resetCursor()
        await fetchPage()
    }

    func finish() {
        guard phase != .submitting else { return }
        resetQuestion()
        questions = []
        confirmedCount = 0
        ratedCount = 0
        summaryAt = Self.summaryInterval
        resetCursor()
        phase = .idle
        generation = UUID()
    }
}

// MARK: - Paging

private extension QuizTrainingViewModel {
    func fetchPage() async {
        validateSession()
        guard phase != .accessLost, phase != .loading else { return }
        let capturedGeneration = generation
        phase = .loading
        let response = await quizService.loadTrainingPage(courseId: courseId, request: cursor.request)
        validateSession()
        guard generation == capturedGeneration, isSessionCurrent else { return }
        guard let page = response.value else {
            phase = .pageFailure
            return
        }
        do {
            try apply(page)
        } catch {
            phase = .pageFailure
        }
    }

    func apply(_ page: TrainingPage) throws {
        if cursor.legacyUnrated, page.questions.contains(where: { $0.isRated != false }) {
            questions = []
            phase = .revisionRequired
            return
        }
        var pageSeen = seen
        var unique: [DTO.QuizQuestionTraining] = []
        for question in page.questions {
            guard let id = question.id, id == TrainingProjection.id(question.quizQuestionWithSolutionDTO),
                  question.isRated != nil else { throw TrainingError.contract }
            if pageSeen.insert(id).inserted { unique.append(question) }
        }
        // A page that announces a successor but adds nothing new would loop forever.
        guard !page.hasNext || !unique.isEmpty else { throw TrainingError.contract }
        try cursor.capture(page)
        seen = pageSeen
        questions = unique
        hasNext = page.hasNext
        cursor.advance()
        prepareQuestion()
    }

    func prepareQuestion() {
        guard let question = currentQuestion else {
            phase = confirmedCount == 0 ? .empty : .summary
            return
        }
        if question.isRated == false, lastPresentedRated != false {
            phase = .unratedConfirmation
        } else {
            lastPresentedRated = question.isRated
            phase = .answering
        }
    }

    func nextQuestion() async {
        if !questions.isEmpty {
            prepareQuestion()
        } else if hasNext {
            await fetchPage()
        } else {
            phase = confirmedCount == 0 ? .empty : .summary
        }
    }

    func resetCursor() {
        cursor = TrainingCursor()
        seen = []
        hasNext = true
        lastPresentedRated = nil
    }

    func removeCurrent() {
        if !questions.isEmpty { questions.removeFirst() }
        resetQuestion()
    }

    func resetQuestion() {
        draft = nil
        frozenSubmission = nil
        lastSubmissionResult = .loading
    }
}

// MARK: - Submission

extension QuizTrainingViewModel {
    func submitAnswer(questionId: Int64, isRated: Bool, answer: DTO.SubmittedAnswerFromLiveClient) async {
        validateSession()
        guard phase == .answering, let question = currentQuestion,
              question.id == questionId, question.isRated == isRated else { return }
        let payload = answer.referencing(questionId: questionId)
        draft = payload
        frozenSubmission = FrozenSubmission(questionId: questionId, isRated: isRated, answer: payload)
        await sendFrozenSubmission()
    }

    /// Sends the same answer again after a response was lost. The answer is the frozen one, never the current draft.
    func retrySubmission() async {
        guard phase == .uncertain else { return }
        await sendFrozenSubmission()
    }

    private func sendFrozenSubmission() async {
        validateSession()
        guard phase != .accessLost, let frozen = frozenSubmission else { return }
        let capturedGeneration = generation
        phase = .submitting
        let response = await quizService.submitTrainingAnswer(courseId: courseId,
                                                              questionId: frozen.questionId,
                                                              isRated: frozen.isRated,
                                                              answer: frozen.answer)
        validateSession()
        guard generation == capturedGeneration, currentQuestion?.id == frozen.questionId, isSessionCurrent else { return }
        guard let result = response.value, isValid(result, for: frozen) else {
            phase = .uncertain
            return
        }
        lastSubmissionResult = .done(response: result)
        confirmedCount += 1
        progressRevision += 1
        if frozen.isRated { ratedCount += 1 }
        phase = .evaluated
    }

    private func isValid(_ result: DTO.SubmittedAnswerAfterEvaluation, for frozen: FrozenSubmission) -> Bool {
        if let id = result.question?.id, id != frozen.questionId { return false }
        guard let question = currentQuestion else { return false }
        return TrainingProjection.matches(question.quizQuestionWithSolutionDTO, evaluation: result)
    }
}

private struct FrozenSubmission {
    let questionId: Int64
    let isRated: Bool
    let answer: DTO.SubmittedAnswerFromLiveClient
}

private extension DTO.SubmittedAnswerFromLiveClient {
    func referencing(questionId: Int64) -> Self {
        switch self {
        case .multipleChoice(var value):
            value.quizQuestion = .init(id: questionId)
            return .multipleChoice(value)
        case .dragAndDrop(var value):
            value.quizQuestion = .init(id: questionId)
            return .dragAndDrop(value)
        case .shortAnswer(var value):
            value.quizQuestion = .init(id: questionId)
            return .shortAnswer(value)
        }
    }
}
