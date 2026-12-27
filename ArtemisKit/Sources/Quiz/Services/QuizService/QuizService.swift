//
//  QuizService.swift
//  ArtemisKit
//

import Common
import Foundation
import SharedModels

/// Server access of the quiz participation, the quiz training and the leaderboard.
protocol QuizService: Sendable {
    /// The current time of the server. A quiz starts and ends by this clock.
    func loadServerTime() async -> DataState<Date>
    func startParticipation(exerciseId: Int) async -> DataState<DTO.StudentQuizParticipation>
    func joinBatch(exerciseId: Int, password: String?) async -> DataState<DTO.QuizBatch>
    func saveOrSubmitForLiveMode(
        exerciseId: Int,
        submit: Bool,
        answers: [DTO.SubmittedAnswerFromLiveClient]
    ) async -> DataState<DTO.QuizSubmissionBeforeEvaluation>
    func submitForPractice(
        exerciseId: Int,
        answers: [DTO.SubmittedAnswerFromStudent]
    ) async -> DataState<DTO.ResultAfterEvaluationWithSubmission>

    func loadTrainingPage(courseId: Int, request: TrainingPageRequest) async -> DataState<TrainingPage>
    func submitTrainingAnswer(
        courseId: Int,
        questionId: Int64,
        isRated: Bool,
        answer: DTO.SubmittedAnswerFromLiveClient
    ) async -> DataState<DTO.SubmittedAnswerAfterEvaluation>

    func loadLeaderboard(courseId: Int) async -> DataState<DTO.LeaderboardWithCurrentUserEntry>
    func loadLeaderboardVisibility() async -> DataState<Bool?>
    func updateLeaderboardVisibility(_ isVisible: Bool) async -> DataState<Bool>
}

enum QuizServiceFactory {
    static let shared: QuizService = QuizServiceImpl()
}
