import APIClient
import Foundation
import SharedModels
@testable import CourseView

/// Serves recorded payloads by endpoint path and decodes them like the app does.
/// A path is the resource of the request with its query, for example `/api/text/participations/3/text-editor?resultId=5`.
final class ReviewServiceFixture: ReviewService {
    typealias Source = @Sendable (String) async throws -> Data
    private let source: Source

    init(source: @escaping Source) {
        self.source = source
    }

    convenience init(payloads: [String: String] = [:]) {
        self.init { path in
            guard let payload = payloads[path] else { throw ReviewError.http(404) }
            return Data(payload.utf8)
        }
    }

    private func path(of request: some APIRequest) -> String {
        let query = request.params.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
        return "/" + request.resourceName + (query.isEmpty ? "" : "?" + query)
    }

    private func load<Request: APIRequest>(_ request: Request) async throws -> Request.Response {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customISO8601
        return try decoder.decode(Request.Response.self, from: try await source(path(of: request)))
    }

    private func loadText(_ request: some APIRequest) async throws -> String {
        let data = try await source(path(of: request))
        guard let text = String(bytes: data, encoding: .utf8) else { throw ReviewError.identity }
        return text
    }

    func getExerciseDetails(exerciseId: Int) async throws -> ReviewExercise {
        try await load(ReviewServiceImpl.ExerciseDetailsRequest(exerciseId: exerciseId)).exercise
    }

    func getExampleSolution(exerciseId: Int) async throws -> ReviewExercise {
        try await load(ReviewServiceImpl.ExampleSolutionRequest(exerciseId: exerciseId))
    }

    func getCourseScoreMetadata(courseId: Int) async throws -> CourseScoreMetadata {
        try await load(ReviewServiceImpl.CourseScoreMetadataRequest(courseId: courseId))
    }

    func getTextParticipation(participationId: Int, resultId: Int) async throws -> ReviewParticipation {
        try await load(ReviewServiceImpl.TextParticipationRequest(participationId: participationId, resultId: resultId))
    }

    func getProgrammingParticipation(participationId: Int) async throws -> ReviewParticipation {
        try await load(ReviewServiceImpl.ProgrammingParticipationRequest(participationId: participationId))
    }

    func getModelingSubmissions(participationId: Int) async throws -> [ReviewSubmission] {
        try await load(ReviewServiceImpl.ModelingSubmissionsRequest(participationId: participationId))
    }

    func getModelingResult(submissionId: Int, resultId: Int) async throws -> ReviewResult {
        try await load(ReviewServiceImpl.ModelingResultRequest(submissionId: submissionId, resultId: resultId))
    }

    func getQuizResult(exerciseId: Int, participationId: Int, submissionId: Int) async throws -> ReviewQuizResult {
        try await load(ReviewServiceImpl.QuizResultRequest(exerciseId: exerciseId, participationId: participationId, submissionId: submissionId))
    }

    func getFeedback(participationId: Int, resultId: Int) async throws -> [StudentFeedback] {
        try await load(ReviewServiceImpl.FeedbackRequest(participationId: participationId, resultId: resultId))
    }

    func getLongFeedback(feedbackId: Int64) async throws -> String {
        try await loadText(ReviewServiceImpl.LongFeedbackRequest(feedbackId: feedbackId))
    }

    func getBuildLogs(participationId: Int, resultId: Int) async throws -> [ReviewBuildLog] {
        try await load(ReviewServiceImpl.BuildLogsRequest(participationId: participationId, resultId: resultId))
    }

    func getSourceFiles(participationId: Int, commit: String) async throws -> [String] {
        ReviewServiceImpl.filePaths(in: try await load(ReviewServiceImpl.SourceFilesRequest(participationId: participationId, commit: commit)))
    }

    func getSourceFile(participationId: Int, commit: String, file: String) async throws -> String {
        try await loadText(ReviewServiceImpl.SourceFileRequest(participationId: participationId, commit: commit, file: file))
    }

    func getSubmittedFile(path: String) async throws -> Data {
        try await source(path)
    }
}
