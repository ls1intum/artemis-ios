//
//  QuizServiceImpl.swift
//  ArtemisKit
//

import APIClient
import Common
import Foundation
import SharedModels

struct QuizServiceImpl: QuizService {
    private let client = APIClient()

    private struct ServerTimeRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .get }
        var resourceName: String { "api/public/time" }
    }

    func loadServerTime() async -> DataState<Date> {
        switch await client.sendRequest(ServerTimeRequest()) {
        case .success((let response, _)):
            guard let date = QuizServerTime.date(from: response.rawData) else {
                return .failure(error: UserFacingError(title: String(localized: .serverTimeUnreadable)))
            }
            return .done(response: date)
        case .failure(let error):
            return DataState(error: error)
        }
    }

    func startParticipation(exerciseId: Int) async -> DataState<DTO.StudentQuizParticipation> {
        await client.call { client in
            try await client.quizParticipationStartParticipation(path: .init(exerciseId: Int64(exerciseId)))
                .ok.body.json
        }
    }

    func joinBatch(exerciseId: Int, password: String?) async -> DataState<DTO.QuizBatch> {
        await client.call { client in
            try await client.quizExerciseBatchJoinBatch(path: .init(quizExerciseId: Int64(exerciseId)),
                                                        body: .json(.init(password: password)))
                .ok.body.json
        }
    }

    func saveOrSubmitForLiveMode(
        exerciseId: Int,
        submit: Bool,
        answers: [DTO.SubmittedAnswerFromLiveClient]
    ) async -> DataState<DTO.QuizSubmissionBeforeEvaluation> {
        await client.call { client in
            try await client
                .quizSubmissionSaveOrSubmitForLiveMode(path: .init(exerciseId: Int64(exerciseId)),
                                                       query: .init(submit: submit),
                                                       body: .json(.init(submittedAnswers: answers)))
                .ok.body.json
        }
    }

    func submitForPractice(
        exerciseId: Int,
        answers: [DTO.SubmittedAnswerFromStudent]
    ) async -> DataState<DTO.ResultAfterEvaluationWithSubmission> {
        await client.call { client in
            try await client
                .quizSubmissionSubmitForPractice(path: .init(exerciseId: Int64(exerciseId)),
                                                 body: .json(.init(submittedAnswers: answers)))
                .ok.body.json
        }
    }

    func loadTrainingPage(courseId: Int, request: TrainingPageRequest) async -> DataState<TrainingPage> {
        await client.call { client in
            let ok = try await client
                .quizTrainingGetQuizQuestionsForPractice(path: .init(courseId: Int64(courseId)),
                                                         query: .init(page: request.page,
                                                                      size: TrainingPageRequest.size,
                                                                      sort: ["id,asc"],
                                                                      isNewSession: request.isNewSession),
                                                         body: .json(request.questionIDs))
                .ok
            // The server announces further pages only in this header. Continuing without it could skip questions.
            guard let hasNext = ok.headers.xHasNext else { throw TrainingError.missingPagingHeader }
            return TrainingPage(questions: try ok.body.json, hasNext: hasNext)
        }
    }

    func submitTrainingAnswer(
        courseId: Int,
        questionId: Int64,
        isRated: Bool,
        answer: DTO.SubmittedAnswerFromLiveClient
    ) async -> DataState<DTO.SubmittedAnswerAfterEvaluation> {
        await client.call { client in
            try await client
                .quizTrainingSubmitForTraining(path: .init(courseId: Int64(courseId),
                                                           trainingQuestionId: questionId),
                                               query: .init(isRated: isRated),
                                               body: .json(answer))
                .ok.body.json
        }
    }

    func loadLeaderboard(courseId: Int) async -> DataState<DTO.LeaderboardWithCurrentUserEntry> {
        await client.call { client in
            try await client.quizTrainingGetQuizTrainingLeaderboard(path: .init(courseId: Int64(courseId)))
                .ok.body.json
        }
    }

    func loadLeaderboardVisibility() async -> DataState<Bool?> {
        await client.call { client in
            try await client.quizTrainingGetLeaderboardSettings().ok.body.json.showInLeaderboard
        }
    }

    func updateLeaderboardVisibility(_ isVisible: Bool) async -> DataState<Bool> {
        await client.call { client in
            _ = try await client.quizTrainingUpdateLeaderboardSettings(body: .json(.init(showInLeaderboard: isVisible))).ok
            return isVisible
        }
    }
}
