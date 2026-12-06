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

    func startParticipation(exerciseId: Int) async -> DataState<DTO.StudentQuizParticipation> {
        await client.call { client in
            try await client.startParticipation(path: .init(exerciseId: Int64(exerciseId)))
                .ok.body.json
        }
    }

    func joinBatch(exerciseId: Int, password: String?) async -> DataState<DTO.QuizBatch> {
        await client.call { client in
            try await client.joinBatch(path: .init(quizExerciseId: Int64(exerciseId)),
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
                .saveOrSubmitForLiveMode(path: .init(exerciseId: Int64(exerciseId)),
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
                .submitForPractice(path: .init(exerciseId: Int64(exerciseId)),
                                   body: .json(.init(submittedAnswers: answers)))
                .ok.body.json
        }
    }

    func loadTrainingQuestions(courseId: Int) async -> DataState<[DTO.QuizQuestionTraining]> {
        await client.call { client in
            try await client
                .getQuizQuestionsForPractice(path: .init(courseId: Int64(courseId)),
                                             query: .init(isNewSession: true),
                                             body: .json([]))
                .ok.body.json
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
                .submitForTraining(path: .init(courseId: Int64(courseId),
                                               trainingQuestionId: questionId),
                                   query: .init(isRated: isRated),
                                   body: .json(answer))
                .ok.body.json
        }
    }

    func loadLeaderboard(courseId: Int) async -> DataState<DTO.LeaderboardWithCurrentUserEntry> {
        await client.call { client in
            try await client.getQuizTrainingLeaderboard(path: .init(courseId: Int64(courseId)))
                .ok.body.json
        }
    }
}
