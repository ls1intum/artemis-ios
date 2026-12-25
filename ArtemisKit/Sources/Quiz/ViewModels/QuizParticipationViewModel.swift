//
//  QuizParticipationViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.07.26.
//

import APIClient
import Common
import Foundation
import SharedModels
import SwiftyBeaver

@MainActor
@Observable
class QuizParticipationViewModel: QuizViewModel {
    typealias Subscribe = @MainActor (_ topic: String) -> AsyncStream<(any Sendable)?>
    typealias ConnectionStates = @MainActor () -> AsyncStream<ArtemisStompConnectionState>

    /// The time that the message about the start of the quiz may take, as in the web client.
    private static let startMessageTimeout: TimeInterval = 5

    let exercise: QuizExercise
    let courseId: Int
    private let quizService: QuizService
    private let subscribe: Subscribe
    private let connectionStates: ConnectionStates

    var participation: DataState<DTO.StudentQuizParticipation> = .loading
    var loadingQuizStart = false
    var waitingForResults = false
    var submissionSuccessful: Bool?
    var batchStartError: String?
    let isLiveQuiz: Bool
    var savedResults = true
    var autoSaveTimer: Timer?

    var autoSubmitTimer: Timer?

    /// Asks for the questions in case the message about the start of the quiz got lost.
    private(set) var startRefreshTimer: Timer?

    var selectedQuestion = 0

    var answers = [DTO.SubmittedAnswerFromLiveClient]()

    init(exercise: QuizExercise,
         courseId: Int,
         quizService: QuizService = QuizServiceFactory.shared,
         subscribe: @escaping Subscribe = { ArtemisStompClient.shared.subscribe(to: $0) },
         connectionStates: @escaping ConnectionStates = { ArtemisStompClient.shared.connectionStates() }) {
        self.exercise = exercise
        self.courseId = courseId
        self.quizService = quizService
        self.subscribe = subscribe
        self.connectionStates = connectionStates
        isLiveQuiz = exercise.canStartLiveQuiz || exercise.canResumeQuiz && !exercise.canStartPractice
    }

    private var syncQuizTask: Task<Void, Never>?
    private var waitForSolutionsTask: Task<Void, Never>?
    /// The last request with answers. The save at the end of the quiz waits for it, so that an older state never arrives last.
    private var runningSave: Task<Void, Never>?
    /// Whether the last failed request was the submission and not a save.
    private var failedToSubmit = false
    private var isClosed = false
    /// How far the clock of the server is ahead of the clock of the device.
    private var serverTimeOffset: TimeInterval = 0
    private var isServerTimeLoaded = false

    var questionCount: Int {
        switch participation.value {
        case .liveQuiz(let p): p.exercise?.quizQuestions?.count ?? 0
        case .afterQuizEnd(let p): p.exercise?.quizQuestions?.count ?? 0
        default: 0
        }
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

    // MARK: Lifecycle

    func startParticipation() async {
        loadingQuizStart = true
        defer {
            loadingQuizStart = false
        }

        async let serverTime: Void = loadServerTime()
        let participation = await quizService.startParticipation(exerciseId: exercise.id)
        await serverTime

        if isLiveQuiz {
            switch participation.value {
            case .liveQuiz(let quiz):
                resume(quiz)
            case .afterQuizEnd(let quiz):
                showSolutions(of: quiz)
            default: break
            }
        }

        self.participation = participation
        scheduleStartRefresh()
    }

    /// Takes over the answers of the previous submission when the quiz is opened again.
    private func resume(_ quiz: DTO.StudentQuizParticipationWithQuestions) {
        let submission = quiz.submissions?.last
        if let oldAnswers = submission?.submittedAnswers {
            answers = oldAnswers.map { $0.asAnswerFromLiveClient() }
        }
        if submission?.submitted == true || quiz.exercise?.quizBatches?.last?.ended == true {
            submissionSuccessful = true
            waitingForResults = true
        }
    }

    private func showSolutions(of quiz: DTO.StudentQuizParticipationWithSolutions) {
        let submission = quiz.submissions?.last
        let submittedAnswers = submission?.submittedAnswers ?? []
        let isEvaluated = submission?.results?.contains { $0.score != nil } == true
        submissionSuccessful = true
        guard isEvaluated || submittedAnswers.isEmpty else {
            // The server is still evaluating the answers and sends the result when it is done.
            waitingForResults = true
            startWaitingForSolutions()
            return
        }
        waitingForResults = false
        lastSubmissionResults = .done(response: submittedAnswers)
    }

    private func loadServerTime() async {
        guard !isServerTimeLoaded else { return }
        let requestDate = Date.now
        guard case .done(let serverTime) = await quizService.loadServerTime() else { return }
        // The server read its clock about halfway between the request and the response.
        let middle = requestDate.addingTimeInterval(Date.now.timeIntervalSince(requestDate) / 2)
        serverTimeOffset = serverTime.timeIntervalSince(middle)
        isServerTimeLoaded = true
    }

    /// The moment on the clock of the device at which the clock of the server shows `serverDate`.
    func deviceDate(of serverDate: Date) -> Date {
        serverDate.addingTimeInterval(-serverTimeOffset)
    }

    private func scheduleStartRefresh() {
        startRefreshTimer?.invalidate()
        startRefreshTimer = nil
        guard !isClosed,
              case .beforeQuizStart = participation.value,
              let startTime = participation.value?.quizBatches.last?.startTime else { return }
        let refreshDate = deviceDate(of: startTime).addingTimeInterval(Self.startMessageTimeout)
        guard refreshDate > .now else { return }
        let timer = Timer(fire: refreshDate, interval: 0, repeats: false) { [weak self] _ in
            // The timer is added to the main run loop below, so it fires on the main thread.
            MainActor.assumeIsolated {
                guard let self, case .beforeQuizStart = self.participation.value else { return }
                Task {
                    await self.startParticipation()
                }
            }
        }
        startRefreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Messages that are sent while there is no connection are lost, so what they would have told is loaded after a reconnect.
    func refreshAfterReconnects() async {
        var wasInterrupted = false
        for await state in connectionStates() {
            switch state {
            case .connected:
                if wasInterrupted && isWaitingForMessage {
                    await startParticipation()
                }
                wasInterrupted = false
            case .disconnected:
                wasInterrupted = true
            case .connecting: break
            }
        }
    }

    private var isWaitingForMessage: Bool {
        if case .beforeQuizStart = participation.value { return true }
        return isLiveQuiz && waitingForResults
    }

    func joinBatch(password: String? = nil) async {
        let response = await quizService.joinBatch(exerciseId: exercise.id, password: password)

        switch response {
        case .done(let response):
            startWaitingForBatchStart(batchId: response.id)
            if password == nil || response.started == true {
                await startParticipation()
            }
        case .failure:
            batchStartError = password == nil ? String(localized: .joinQuizFailed) : String(localized: .joinQuizWithPasswordFailed)
        default: break
        }
    }

    func startWaitingForQuizStart() {
        guard syncQuizTask == nil else { return }
        syncQuizTask = Task {
            let stream = subscribe("/topic/courses/\(courseId)/quizExercises")

            for await message in stream {
                log.debug("Received Socket update for start")
                if let data = message as? Data,
                   let decoded = try? JSONDecoder().decode(DTO.StudentQuizParticipation.self, from: data) {
                    participation = .done(response: decoded)
                } else {
                    await startParticipation()
                }
            }
        }
    }

    func startWaitingForBatchStart(batchId: Int64?) {
        guard syncQuizTask == nil, let batchId else { return }
        syncQuizTask = Task {
            let stream = subscribe("/topic/courses/\(courseId)/quizExercises/\(batchId)")

            for await message in stream {
                log.debug("Received Socket update for start")
                if let decoded = JSONDecoder.getTypeFromSocketMessage(type: DTO.StudentQuizParticipation.self, message: message) {
                    participation = .done(response: decoded)
                } else {
                    await startParticipation()
                }
            }
        }
    }

    func startWaitingForSolutions() {
        guard waitForSolutionsTask == nil, !isClosed else { return }
        waitForSolutionsTask = Task {
            let stream = subscribe("/user/topic/exercise/\(exercise.id)/participation")

            for await message in stream {
                log.debug("Received Socket update for solution")
                if let decoded = JSONDecoder.getTypeFromSocketMessage(type: DTO.StudentQuizParticipation.self, message: message) {
                    participation = .done(response: decoded)
                    switch decoded {
                    case .afterQuizEnd(let result):
                        waitingForResults = false
                        waitForSolutionsTask?.cancel()
                        waitForSolutionsTask = nil
                        if let answers = result.submissions?.last(where: { $0.submitted == true })?.submittedAnswers {
                            lastSubmissionResults = .done(response: answers)
                        }
                    default: break
                    }
                }
            }
        }
    }

    func startAutoSave() {
        guard isLiveQuiz, !isClosed, !hasSubmitted, !waitingForResults, submissionSuccessful != true else { return }
        autoSaveTimer?.invalidate()
        autoSaveTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated {
                self.runningSave = Task(priority: .utility) {
                    await self.submitAnswers(submit: false)
                }
            }
        }
    }

    func registerSubmit(at time: Date) {
        autoSubmitTimer?.invalidate()

        if isLiveQuiz {
            // Live Quizzes are auto submitted -> just listen for changes
            startWaitingForSolutions()
        }
        autoSubmitTimer = Timer(fire: time, interval: 0, repeats: false) { [weak self] _ in
            // The timer is added to the main run loop below, so it fires on the main thread.
            guard let self else {
                return
            }
            MainActor.assumeIsolated {
                self.autoSaveTimer?.invalidate()
                self.autoSaveTimer = nil

                // Live mode -> save the last changes and wait for solutions if not yet available
                if self.isLiveQuiz && !self.hasSubmitted {
                    self.waitingForResults = true
                    Task {
                        await self.saveAtQuizEnd()
                    }
                }

                // Unsubmitted practice mode -> submit at deadline
                if !self.isLiveQuiz && !self.hasSubmitted {
                    Task {
                        await self.submit()
                    }
                }
                // A timer that does not repeat invalidates itself after it fired.
            }
        }

        if let autoSubmitTimer {
            RunLoop.main.add(autoSubmitTimer, forMode: .common)
        }
    }

    func onSyncDisappear() {
        syncQuizTask?.cancel()
        syncQuizTask = nil
    }

    /// Ends everything that runs for the quiz after its screen was closed. Unsaved changes are saved once more.
    func close() async {
        isClosed = true
        autoSaveTimer?.invalidate()
        autoSaveTimer = nil
        autoSubmitTimer?.invalidate()
        autoSubmitTimer = nil
        startRefreshTimer?.invalidate()
        startRefreshTimer = nil
        waitForSolutionsTask?.cancel()
        waitForSolutionsTask = nil
        onSyncDisappear()

        await runningSave?.value
        if isLiveQuiz && !hasSubmitted && !savedResults && submissionSuccessful != true {
            await submitAnswers(submit: false)
        }
    }

    // MARK: Navigation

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

    // MARK: Submit

    func submit() async {
        if isLiveQuiz {
            autoSaveTimer?.invalidate()
            autoSaveTimer = nil
            let submission = Task {
                await submitAnswers(submit: true)
            }
            runningSave = submission
            await submission.value
        } else {
            await submitAnswersForPractice()
        }
    }

    /// Repeats the request that failed. A failed save stays a save, because a submission is final.
    func retry() async {
        submissionSuccessful = nil
        if !isLiveQuiz || failedToSubmit {
            await submit()
        } else if waitingForResults {
            await saveAtQuizEnd()
        } else {
            await submitAnswers(submit: false)
        }
    }

    /// Saves the changes since the last save. The server still accepts them for a few seconds after the end of the quiz.
    private func saveAtQuizEnd() async {
        await runningSave?.value
        guard submissionSuccessful != true else { return }
        if !savedResults {
            await submitAnswers(submit: false)
        }
        if savedResults {
            submissionSuccessful = true
        }
    }

    private func submitAnswers(submit: Bool) async {
        let sentAnswers = answers
        let submission = await quizService.saveOrSubmitForLiveMode(
            exerciseId: exercise.id, submit: submit, answers: sentAnswers)
        switch submission {
        case .done(let response):
            // Changes that were made during the request are not saved yet.
            savedResults = answers == sentAnswers
            if response.submitted == true {
                submissionSuccessful = true
                waitingForResults = true
                autoSubmitTimer?.invalidate()
                autoSubmitTimer = nil
                startWaitingForSolutions()
            }
        default:
            // A save that fails after the submission does not matter any more.
            guard submissionSuccessful != true else { return }
            submissionSuccessful = false
            failedToSubmit = submit
            startAutoSave()
        }
    }

    private func submitAnswersForPractice() async {
        let studentAnswers: [DTO.SubmittedAnswerFromStudent] = answers.compactMap {
            $0.asAnswerFromStudent()
        }

        let submission = await quizService.submitForPractice(exerciseId: exercise.id, answers: studentAnswers)

        switch submission {
        case .done(let result):
            if let answers = result.submission?.submittedAnswers {
                lastSubmissionResults = .done(response: answers)
            }
            submissionSuccessful = true
        default: submissionSuccessful = false
        }
    }
}
