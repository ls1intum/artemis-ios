//
//  ExerciseDetailViewModel.swift
//
//
//  Created by Nityananda Zbil on 14.06.24.
//

import Common
import DesignLibrary
import Foundation
import Navigation
import SharedModels
import SharedServices
import UserStore

@MainActor
@Observable
final class ExerciseDetailViewModel {
    let courseId: Int
    let exerciseId: Int

    var exercise: DataState<Exercise>
    var problemStatementRendered: DataState<String> = .loading
    var problemStatementRenderedDark: DataState<String> = .loading
    var channel: DataState<Channel> = .loading

    var showQuizParticipation = false
    var showTextParticipation = false
    var latestResultId: Int?
    var participationId: Int?

    // MARK: Web view
    var isWebViewLoading = true
    var webViewHeight = CGFloat.s

    private let exerciseService: ExerciseService
    private let problemStatementService: ProblemStatementService
    private let userSession: UserSession
    private let reviewService: ReviewService
    private let participationDidChange: @MainActor () async -> Void
    /// The number of the newest load of the problem statement, by whether it is for the dark mode.
    private var newestProblemStatementLoad = [Bool: Int]()
    private var startedExerciseRefreshes = 0
    /// The number of the refresh whose answer is shown.
    private var shownExerciseRefresh = 0
    var scorePrecision = 1

    /// The link of the exercise once it is loaded.
    var webLink: SharedWebLink? {
        guard let exercise = exercise.value, let webLinks = ArtemisWebLinks(session: userSession) else {
            return nil
        }
        return SharedWebLink(title: exercise.baseExercise.title, url: webLinks.exercise(id: exerciseId, courseId: courseId))
    }

    init(
        courseId: Int,
        exerciseId: Int,
        exercise: DataState<Exercise>,
        exerciseService: ExerciseService = ExerciseServiceFactory.shared,
        problemStatementService: ProblemStatementService = ProblemStatementServiceFactory.shared,
        userSession: UserSession = UserSessionFactory.shared,
        reviewService: ReviewService = ReviewServiceFactory.shared,
        participationDidChange: @escaping @MainActor () async -> Void = {}
    ) {
        self.courseId = courseId
        self.exerciseId = exerciseId

        self.exercise = exercise
        self.problemStatementRendered = .loading

        self.exerciseService = exerciseService
        self.problemStatementService = problemStatementService
        self.userSession = userSession
        self.reviewService = reviewService
        self.participationDidChange = participationDidChange
    }

    func loadExercise() async {
        if let exercise = exercise.value {
            if case .quiz(let quiz) = exercise, quiz.quizMode == nil {
                // Not enough data available to open quiz -> load new
                await refreshExercise()
            } else {
                setParticipationAndResultId(from: exercise, preserveKnownParticipation: true)
            }
        } else {
            await refreshExercise()
        }
    }

    func loadReviewMetadata() async {
        guard let details = try? await reviewService.getExerciseDetails(exerciseId: exerciseId),
              details.id == exerciseId, details.course?.id == courseId else { return }
        scorePrecision = ReviewScore.clampedPrecision(details.course?.accuracyOfScores)
    }

    /// A failed request keeps the exercise that is shown, and so does one that is answered after a newer one or
    /// after the login changed.
    @discardableResult
    func refreshExercise() async -> DataState<Exercise> {
        await refreshExerciseUnlessOutdated() ?? exercise
    }

    /// - Returns: `nil` if the answer is outdated and therefore dropped.
    private func refreshExerciseUnlessOutdated() async -> DataState<Exercise>? {
        startedExerciseRefreshes += 1
        let refresh = startedExerciseRefreshes
        let sessionID = userSession.sessionID
        let refreshed = await exerciseService.getExercise(exerciseId: exerciseId)
        guard refresh > shownExerciseRefresh, userSession.sessionID == sessionID else { return nil }
        if let exercise = refreshed.value {
            shownExerciseRefresh = refresh
            self.exercise = refreshed
            setParticipationAndResultId(from: exercise)
        } else if exercise.value == nil {
            shownExerciseRefresh = refresh
            exercise = refreshed
        }
        return refreshed
    }

    /// The problem statement and the results of its tests can have changed on the server, so it is rendered again wherever
    /// it is already shown.
    func refreshExerciseAndProblemStatement() async {
        await UserSession.withRequiredSession(userSession.sessionID) {
            // The newer refresh renders the problem statement by itself.
            guard await refreshExerciseUnlessOutdated() != nil, exercise.value != nil else { return }
            // Both loads start now, so that a newer refresh replaces the second one even while the first one is running.
            let load = problemStatementRendered.value == nil ? nil : startProblemStatementLoad(darkMode: false)
            let darkLoad = problemStatementRenderedDark.value == nil ? nil : startProblemStatementLoad(darkMode: true)
            if let load {
                await renderProblemStatement(darkMode: false, load: load)
            }
            if let darkLoad {
                await renderProblemStatement(darkMode: true, load: darkLoad)
            }
        }
    }

    /// The student has left the participation of the exercise. Starting it created a participation on the server, so the
    /// exercise and whatever lists it, such as the exercises of the course, have to show it as started.
    func participationDidEnd() async {
        startedExerciseRefreshes += 1
        let refresh = startedExerciseRefreshes
        let sessionID = userSession.sessionID
        let refreshed = await exerciseService.getExercise(exerciseId: exerciseId)
        guard userSession.sessionID == sessionID else { return }
        guard let exercise = refreshed.value else {
            // What is shown stays, as the participation was started anyway. Older answers do not know the participation.
            shownExerciseRefresh = max(shownExerciseRefresh, refresh)
            return
        }
        if refresh > shownExerciseRefresh {
            shownExerciseRefresh = refresh
            self.exercise = refreshed
            setParticipationAndResultId(from: exercise, preserveKnownParticipation: true)
        }
        await participationDidChange()
    }

    /// The text and the test results of one login are never sent with the credentials of the next.
    func loadRenderedProblemStatement(darkMode: Bool) async {
        await UserSession.withRequiredSession(userSession.sessionID) {
            await renderProblemStatement(darkMode: darkMode, load: startProblemStatementLoad(darkMode: darkMode))
        }
    }

    private func startProblemStatementLoad(darkMode: Bool) -> Int {
        let load = newestProblemStatementLoad[darkMode, default: 0] + 1
        newestProblemStatementLoad[darkMode] = load
        return load
    }

    /// Only the newest load of an appearance shows its answer, as an older one can be answered later.
    private func renderProblemStatement(darkMode: Bool, load: Int) async {
        let sessionID = userSession.sessionID
        // An answer to the former login is not for the next one.
        func isCurrent() -> Bool {
            newestProblemStatementLoad[darkMode] == load && userSession.sessionID == sessionID
        }
        guard isCurrent() else { return }
        if exercise.value?.baseExercise.problemStatement == nil,
           case .failure(let error) = await refreshExercise() {
            guard isCurrent() else { return }
            setRenderedProblemStatement(.failure(error: error), darkMode: darkMode)
            return
        }
        guard isCurrent() else { return }
        guard let problemStatement = exercise.value?.baseExercise.problemStatement else {
            setRenderedProblemStatement(.done(response: ""), darkMode: darkMode)
            return
        }

        let testedResult = exercise.value?.testedResult
        let testResults = await loadTestResults(of: testedResult)
        // After another login, the request is refused instead of being sent.
        guard newestProblemStatementLoad[darkMode] == load else { return }
        let result = await problemStatementService.getRenderedProblemStatement(for: problemStatement, testResults: testResults, darkMode: darkMode)
        guard isCurrent() else { return }
        guard exercise.value?.baseExercise.problemStatement == problemStatement, exercise.value?.testedResult == testedResult else {
            // The exercise was refreshed while its former problem statement or test results were rendered.
            await renderProblemStatement(darkMode: darkMode, load: startProblemStatementLoad(darkMode: darkMode))
            return
        }
        let shown = darkMode ? problemStatementRenderedDark : problemStatementRendered
        // A failed request keeps the problem statement that is shown.
        guard result.value != nil || shown.value == nil else { return }
        setRenderedProblemStatement(result, darkMode: darkMode)
    }

    /// The problem statement is worth showing without the state of its tasks, so a failed request is no error here.
    private func loadTestResults(of result: TestedResult?) async -> [ProblemStatementTestResult] {
        guard let result else { return [] }
        return await problemStatementService.getTestResults(participationId: result.participationId, resultId: result.resultId).value ?? []
    }

    private func setRenderedProblemStatement(_ rendered: DataState<String>, darkMode: Bool) {
        if darkMode {
            problemStatementRenderedDark = rendered
        } else {
            problemStatementRendered = rendered
        }
    }

    func loadAssociatedChannel() async {
        channel = await ExerciseChannelServiceFactory.shared.getAssociatedChannel(for: exerciseId, in: courseId)
    }

    private func setParticipationAndResultId(from exercise: Exercise, preserveKnownParticipation: Bool = false) {
        let participation = exercise.getSpecificStudentParticipation(testRun: false)
        if let participation {
            participationId = participation.id
        } else if !preserveKnownParticipation {
            participationId = nil
        }
        // The latest result is the first rated result in the sorted array (=newest)
        if let latestResultId = exercise.baseExercise.latestRatedResult?.id {
            self.latestResultId = latestResultId
        }
    }
}

extension ExerciseDetailViewModel {
    var score: String {
        let latestRatedResult = exercise.value?.baseExercise.latestRatedResult

        guard let resultScore = latestRatedResult?.score else { return "—" }
        return ReviewScore.points(score: resultScore, maximum: exercise.value?.baseExercise.maxPoints, precision: scorePrecision)?.clean ?? "—"
    }

    var reviewReferences: [ReviewReference] {
        guard let exercise = exercise.value else { return [] }
        return (exercise.baseExercise.studentParticipations ?? []).flatMap { participation -> [ReviewReference] in
            let source = participation.baseParticipation
            return (source.submissions ?? []).flatMap { submission -> [ReviewReference] in
                let work = submission.baseSubmission
                guard let submissionID = work.id else { return [] }
                return (work.results ?? []).compactMap { result -> ReviewReference? in
                    guard let result, let resultID = result.id else { return nil }
                    return ReviewReference(courseID: courseId, exerciseID: exerciseId, participationID: source.id,
                                           submissionID: submissionID, resultID: resultID, submissionDate: work.submissionDate,
                                           completionDate: result.completionDate, rated: result.rated)
                }
            }
        }.sorted { ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast) }
    }

    var isFeedbackButtonVisible: Bool {
        switch exercise.value {
        case .fileUpload, .programming, .text, .modeling, .quiz:
            return true
        default:
            return false
        }
    }

    var isExerciseParticipationAvailable: Bool {
        switch exercise.value {
        case .quiz, .text: true
        default: false
        }
    }

    /// A text exercise can only be started before its due date. A participation can always be opened, also to read it.
    var isTextParticipationAvailable: Bool {
        guard case .text(let text) = exercise.value else { return false }
        return participationId != nil || (text.dueDate ?? .distantFuture) > .now
    }
}

extension BaseExercise {
    var latestRatedResult: Result? {
        guard let participations = studentParticipations else { return nil }

        var allRatedResults: [Result] = []

        for participation in participations {
            let submissions = participation.baseParticipation.submissions ?? []
            for submission in submissions {
                let results = submission.baseSubmission.results ?? []
                let ratedResults = results.compactMap { $0 }.filter { $0.rated == true }
                allRatedResults.append(contentsOf: ratedResults)
            }
        }

        return allRatedResults.max(by: {
            ($0.completionDate ?? .distantPast) < ($1.completionDate ?? .distantPast)
        })
    }
}
