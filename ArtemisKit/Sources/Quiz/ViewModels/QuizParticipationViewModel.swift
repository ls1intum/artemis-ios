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
    let quizService: QuizService
    private let subscribe: Subscribe
    let connectionStates: ConnectionStates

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

    /// Whether the messages of the server arrive, or nil until that is known.
    var isConnected: Bool?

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
    private var didRefreshOverdueStart = false
    /// The requests can overlap, and only the answer to the latest one counts.
    private var startRequestCount = 0
    /// A submission is final, so the answers cannot be changed any more while it is sent.
    private(set) var isSubmitting = false

    // MARK: Lifecycle

    func startParticipation() async {
        startRequestCount += 1
        let request = startRequestCount
        loadingQuizStart = true
        defer {
            if request == startRequestCount {
                loadingQuizStart = false
            }
        }

        async let serverTime: Void = loadServerTime()
        let participation = await quizService.startParticipation(exerciseId: exercise.id)
        await serverTime
        // Something newer can have arrived in the meantime, as a message or as the answer to a later request.
        guard !isClosed, request == startRequestCount, !isOutdated(participation) else { return }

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

    private func loadServerTime() async {
        guard !isServerTimeLoaded else { return }
        let requestDate = Date.now
        // An overlapping request can have loaded the time meanwhile. The first answer counts, as it had the shortest way.
        guard case .done(let serverTime) = await quizService.loadServerTime(), !isServerTimeLoaded else { return }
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
        if refreshDate <= .now {
            // The message can have been sent before anything waited for it. One more request is enough to find out.
            guard !didRefreshOverdueStart else { return }
            didRefreshOverdueStart = true
        }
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

    func startWaitingForQuizStart() {
        guard syncQuizTask == nil, !isClosed else { return }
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
        guard syncQuizTask == nil, !isClosed, let batchId else { return }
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
                guard self.runningSave == nil else { return }
                Task(priority: .utility) {
                    await self.send(submit: false)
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
            await send(submit: false)
        }
    }

    // MARK: Submit

    func submit() async {
        // The time of a practice quiz can end while the student submits, and the other way round.
        guard !isSubmitting, submissionSuccessful != true else { return }
        isSubmitting = true
        if isLiveQuiz {
            autoSaveTimer?.invalidate()
            autoSaveTimer = nil
            await send(submit: true)
        } else {
            await submitAnswersForPractice()
        }
        isSubmitting = false
    }

    /// Repeats the request that failed. A failed save stays a save, because a submission is final.
    func retry() async {
        submissionSuccessful = nil
        if !isLiveQuiz || failedToSubmit {
            await submit()
        } else if waitingForResults {
            await saveAtQuizEnd()
        } else {
            await send(submit: false)
        }
    }

    /// Saves the changes since the last save. The server still accepts them for a few seconds after the end of the quiz.
    private func saveAtQuizEnd() async {
        await runningSave?.value
        guard submissionSuccessful != true else { return }
        if !savedResults {
            await send(submit: false)
        }
        if savedResults {
            submissionSuccessful = true
        }
    }

    /// Sends the answers after all earlier requests, so that an older state never replaces a newer one on the server.
    private func send(submit: Bool) async {
        let previous = runningSave
        let request = Task {
            await previous?.value
            await submitAnswers(submit: submit)
        }
        runningSave = request
        await request.value
        if runningSave == request {
            runningSave = nil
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
            if submit {
                // The alert about the failure takes over whether the quiz is disabled, and its buttons have to work.
                isSubmitting = false
            }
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
        // The alert about a failure needs a quiz that is not disabled.
        isSubmitting = false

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
