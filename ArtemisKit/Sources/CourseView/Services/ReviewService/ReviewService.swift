//
//  ReviewService.swift
//  ArtemisKit
//

import Foundation
import SharedModels

/// Reads the released results of the signed-in student.
protocol ReviewService: Sendable {
    func getExerciseDetails(exerciseId: Int) async throws -> ReviewExercise
    func getExampleSolution(exerciseId: Int) async throws -> ReviewExercise
    func getCourseScoreMetadata(courseId: Int) async throws -> CourseScoreMetadata

    func getTextParticipation(participationId: Int, resultId: Int) async throws -> ReviewParticipation
    func getProgrammingParticipation(participationId: Int) async throws -> ReviewParticipation
    func getModelingSubmissions(participationId: Int) async throws -> [ReviewSubmission]
    func getModelingResult(submissionId: Int, resultId: Int) async throws -> ReviewResult
    func getQuizResult(exerciseId: Int, participationId: Int, submissionId: Int) async throws -> ReviewQuizResult

    func getFeedback(participationId: Int, resultId: Int) async throws -> [StudentFeedback]
    func getLongFeedback(feedbackId: Int64) async throws -> String
    func getBuildLogs(participationId: Int, resultId: Int) async throws -> [ReviewBuildLog]
    /// The paths of all files of the commit in alphabetical order.
    func getSourceFiles(participationId: Int, commit: String) async throws -> [String]
    func getSourceFile(participationId: Int, commit: String, file: String) async throws -> String

    /// The submitted file of a file upload exercise.
    func getSubmittedFile(path: String) async throws -> Data
}

enum ReviewServiceFactory {
    static let shared: ReviewService = ReviewServiceImpl()
}

enum ReviewError: Error, Equatable {
    case identity
    case notText
    case denied
    case http(Int)
    case invalidURL
}

extension ReviewService {
    /// The score precision of the course, which is part of the course settings.
    func getScorePrecision(courseId: Int) async throws -> Int {
        let metadata = try await getCourseScoreMetadata(courseId: courseId)
        guard metadata.id == courseId else { throw ReviewError.identity }
        return ReviewScore.clampedPrecision(metadata.accuracyOfScores)
    }

    /// Loads exactly the assessed submission and result of the reference, never a newer draft.
    func loadReview(_ reference: ReviewReference) async throws -> ReviewDocument {
        let exercise = try await getExerciseDetails(exerciseId: reference.exerciseID)
        guard exercise.id == reference.exerciseID, exercise.exerciseGroup == nil,
              exercise.course?.id == nil || exercise.course?.id == reference.courseID else { throw ReviewError.identity }
        let source = try await assessedSource(reference, exercise: exercise)
        let result = source.result ?? source.submission.results?.compactMap { $0 }.first(where: { $0.id == reference.resultID })
        guard let result, result.id == reference.resultID else { throw ReviewError.identity }
        let feedback: [StudentFeedback]
        switch exercise.type {
        case "quiz":
            feedback = []
        case "modeling":
            feedback = result.feedbacks ?? []
        default:
            feedback = try await getFeedback(participationId: reference.participationID, resultId: reference.resultID)
        }
        return ReviewDocument(reference: reference, exercise: exercise, submission: source.submission,
                              result: result, feedback: feedback, quiz: source.quiz, practice: source.practice)
    }
}

private struct ReviewSource {
    let submission: ReviewSubmission
    var result: ReviewResult?
    var quiz: DTO.StudentQuizParticipation?
    var practice: Bool?
}

private extension ReviewService {
    func assessedSource(_ reference: ReviewReference, exercise: ReviewExercise) async throws -> ReviewSource {
        switch exercise.type {
        case "text":
            let participation = try await getTextParticipation(participationId: reference.participationID, resultId: reference.resultID)
            return try source(of: participation, reference: reference)
        case "programming":
            let participation = try await getProgrammingParticipation(participationId: reference.participationID)
            return try source(of: participation, reference: reference)
        case "modeling":
            return try await modelingSource(reference)
        case "quiz":
            return try await quizSource(reference)
        case "file-upload":
            guard let participation = exercise.studentParticipations?.first(where: { $0.id == reference.participationID }) else {
                throw ReviewError.identity
            }
            return try source(of: participation, reference: reference)
        default:
            throw ReviewError.identity
        }
    }

    func source(of participation: ReviewParticipation, reference: ReviewReference) throws -> ReviewSource {
        guard participation.id == reference.participationID else { throw ReviewError.identity }
        let submission = try participation.assessedSubmission(submissionID: reference.submissionID, resultID: reference.resultID)
        return ReviewSource(submission: submission, practice: participation.testRun)
    }

    func modelingSource(_ reference: ReviewReference) async throws -> ReviewSource {
        let submissions = try await getModelingSubmissions(participationId: reference.participationID)
        let participation = ReviewParticipation(id: reference.participationID, submissions: submissions)
        let submission = try participation.assessedSubmission(submissionID: reference.submissionID, resultID: reference.resultID)
        guard let result = submission.results?.compactMap({ $0 }).first(where: { $0.id == reference.resultID }) else {
            throw ReviewError.identity
        }
        if result.feedbacks?.isEmpty == false || result.assessmentType?.hasPrefix("AUTOMATIC") == true {
            return ReviewSource(submission: submission, result: result)
        }
        let assessment = try await getModelingResult(submissionId: reference.submissionID, resultId: reference.resultID)
        guard assessment.id == reference.resultID else { throw ReviewError.identity }
        return ReviewSource(submission: submission, result: assessment)
    }

    func quizSource(_ reference: ReviewReference) async throws -> ReviewSource {
        let quizResult = try await getQuizResult(exerciseId: reference.exerciseID,
                                                 participationId: reference.participationID,
                                                 submissionId: reference.submissionID)
        let participation = quizResult.participation
        guard participation.id == reference.participationID else { throw ReviewError.identity }
        let submission = try participation.assessedSubmission(submissionID: reference.submissionID, resultID: reference.resultID)
        return ReviewSource(submission: submission, quiz: quizResult.quiz, practice: participation.testRun)
    }
}
