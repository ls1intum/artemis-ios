//
//  ReviewServiceImpl.swift
//  ArtemisKit
//

import APIClient
import Common
import Foundation
import SharedModels
import UserStore

struct ReviewServiceImpl: ReviewService {
    let client = APIClient()

    // MARK: Exercise

    struct ExerciseDetailsRequest: APIRequest {
        typealias Response = Details

        struct Details: Decodable {
            let exercise: ReviewExercise
        }

        let exerciseId: Int

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/exercise/exercises/\(exerciseId)/details"
        }
    }

    func getExerciseDetails(exerciseId: Int) async throws -> ReviewExercise {
        try await send(ExerciseDetailsRequest(exerciseId: exerciseId)).exercise
    }

    struct ExampleSolutionRequest: APIRequest {
        typealias Response = ReviewExercise

        let exerciseId: Int

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/exercise/exercises/\(exerciseId)/example-solution"
        }
    }

    func getExampleSolution(exerciseId: Int) async throws -> ReviewExercise {
        let exercise = try await send(ExampleSolutionRequest(exerciseId: exerciseId))
        guard exercise.id == exerciseId else { throw ReviewError.identity }
        return exercise
    }

    struct CourseScoreMetadataRequest: APIRequest {
        typealias Response = CourseScoreMetadata

        let courseId: Int

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/course/courses/\(courseId)/for-overview"
        }
    }

    func getCourseScoreMetadata(courseId: Int) async throws -> CourseScoreMetadata {
        try await send(CourseScoreMetadataRequest(courseId: courseId))
    }

    // MARK: Submissions and results

    struct TextParticipationRequest: APIRequest {
        typealias Response = ReviewParticipation

        let participationId: Int
        let resultId: Int

        var method: HTTPMethod { .get }

        var params: [URLQueryItem] {
            [URLQueryItem(name: "resultId", value: String(resultId))]
        }

        var resourceName: String {
            "api/text/participations/\(participationId)/text-editor"
        }
    }

    func getTextParticipation(participationId: Int, resultId: Int) async throws -> ReviewParticipation {
        try await send(TextParticipationRequest(participationId: participationId, resultId: resultId))
    }

    struct ProgrammingParticipationRequest: APIRequest {
        typealias Response = ReviewParticipation

        let participationId: Int

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/programming/programming-exercise-participations/\(participationId)/student-participation-with-all-results"
        }
    }

    func getProgrammingParticipation(participationId: Int) async throws -> ReviewParticipation {
        try await send(ProgrammingParticipationRequest(participationId: participationId))
    }

    struct ModelingSubmissionsRequest: APIRequest {
        typealias Response = [ReviewSubmission]

        let participationId: Int

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/modeling/participations/\(participationId)/submissions-with-results"
        }
    }

    func getModelingSubmissions(participationId: Int) async throws -> [ReviewSubmission] {
        try await send(ModelingSubmissionsRequest(participationId: participationId))
    }

    struct ModelingResultRequest: APIRequest {
        typealias Response = ReviewResult

        let submissionId: Int
        let resultId: Int

        var method: HTTPMethod { .get }

        var params: [URLQueryItem] {
            [URLQueryItem(name: "resultId", value: String(resultId))]
        }

        var resourceName: String {
            "api/modeling/modeling-submissions/\(submissionId)/result"
        }
    }

    func getModelingResult(submissionId: Int, resultId: Int) async throws -> ReviewResult {
        try await send(ModelingResultRequest(submissionId: submissionId, resultId: resultId))
    }

    struct QuizResultRequest: APIRequest {
        typealias Response = ReviewQuizResult

        let exerciseId: Int
        let participationId: Int
        let submissionId: Int

        var method: HTTPMethod { .get }

        var params: [URLQueryItem] {
            [URLQueryItem(name: "submissionId", value: String(submissionId))]
        }

        var resourceName: String {
            "api/quiz/quiz-exercises/\(exerciseId)/participations/\(participationId)/result"
        }
    }

    func getQuizResult(exerciseId: Int, participationId: Int, submissionId: Int) async throws -> ReviewQuizResult {
        try await send(QuizResultRequest(exerciseId: exerciseId, participationId: participationId, submissionId: submissionId))
    }

    // MARK: Feedback

    struct FeedbackRequest: APIRequest {
        typealias Response = [StudentFeedback]

        let participationId: Int
        let resultId: Int

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/assessment/participations/\(participationId)/results/\(resultId)/details"
        }
    }

    func getFeedback(participationId: Int, resultId: Int) async throws -> [StudentFeedback] {
        try await send(FeedbackRequest(participationId: participationId, resultId: resultId))
    }

    struct LongFeedbackRequest: APIRequest {
        typealias Response = RawResponse

        let feedbackId: Int64

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/assessment/feedbacks/\(feedbackId)/long-feedback"
        }
    }

    func getLongFeedback(feedbackId: Int64) async throws -> String {
        try await send(LongFeedbackRequest(feedbackId: feedbackId)).rawData
    }

    struct BuildLogsRequest: APIRequest {
        typealias Response = [ReviewBuildLog]

        let participationId: Int
        let resultId: Int

        var method: HTTPMethod { .get }

        var params: [URLQueryItem] {
            [URLQueryItem(name: "resultId", value: String(resultId))]
        }

        var resourceName: String {
            "api/programming/participations/\(participationId)/buildlogs"
        }
    }

    func getBuildLogs(participationId: Int, resultId: Int) async throws -> [ReviewBuildLog] {
        try await send(BuildLogsRequest(participationId: participationId, resultId: resultId))
    }

    // MARK: Files

    struct SourceFilesRequest: APIRequest {
        /// The kind of each entry, `FILE` or `FOLDER`, by its path.
        typealias Response = [String: String]

        let participationId: Int
        let commit: String

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/programming/participations/\(participationId)/repository/commits/\(commit)/files"
        }
    }

    func getSourceFiles(participationId: Int, commit: String) async throws -> [String] {
        guard Self.isImmutable(commit) else { throw ReviewError.identity }
        return Self.filePaths(in: try await send(SourceFilesRequest(participationId: participationId, commit: commit)))
    }

    static func filePaths(in entries: SourceFilesRequest.Response) -> [String] {
        entries.filter { $0.value == "FILE" }.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Only an immutable commit identifies the assessed code. A branch name would show newer work.
    private static func isImmutable(_ commit: String) -> Bool {
        commit.count == 40 && commit.allSatisfy(\.isHexDigit)
    }

    struct SourceFileRequest: APIRequest {
        typealias Response = RawResponse

        let participationId: Int
        let commit: String
        let file: String

        var method: HTTPMethod { .get }

        var params: [URLQueryItem] {
            [URLQueryItem(name: "file", value: file)]
        }

        var resourceName: String {
            "api/programming/participations/\(participationId)/repository/commits/\(commit)/file"
        }
    }

    func getSourceFile(participationId: Int, commit: String, file: String) async throws -> String {
        guard Self.isImmutable(commit) else { throw ReviewError.identity }
        return try Self.text(of: try await send(SourceFileRequest(participationId: participationId, commit: commit, file: file)).rawData)
    }

    /// The list of files also offers archives and images, which cannot be shown as text.
    static func text(of source: String) throws -> String {
        guard !source.contains("\0") else { throw ReviewError.notText }
        return source
    }

    struct SubmittedFileRequest: APIRequest {
        typealias Response = DataResponse

        /// Percent-encoded path and query of a file of the signed-in server.
        let resourceName: String

        var method: HTTPMethod { .get }
    }

    func getSubmittedFile(path: String) async throws -> Data {
        guard let baseURL = UserSessionFactory.shared.institution?.baseURL,
              let url = Self.fileURL(for: path, baseURL: baseURL),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw ReviewError.invalidURL }
        let query = components.percentEncodedQuery.map { "?" + $0 } ?? ""
        return try await send(SubmittedFileRequest(resourceName: components.percentEncodedPath + query)).data
    }

    /// Submitted files are only loaded from the server the student is signed in to.
    static func fileURL(for path: String, baseURL: URL) -> URL? {
        let isEndpoint = path.hasPrefix("/api/") || path.hasPrefix("api/") || URL(string: path)?.scheme != nil
        let resolved = isEndpoint ? path : "/api/core/files/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: resolved, relativeTo: baseURL)?.absoluteURL,
              url.scheme == baseURL.scheme, url.host() == baseURL.host(), url.port == baseURL.port,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    // MARK: Helpers

    private func send<Request: APIRequest>(_ request: Request) async throws -> Request.Response {
        switch await client.sendRequest(request) {
        case let .success((response, _)):
            return response
        case let .failure(error):
            if let reviewError = ReviewError(error) {
                throw reviewError
            }
            throw error
        }
    }
}

extension ReviewError {
    /// A missing permission is told apart from a missing result and from a failing server.
    init?(_ error: APIClientError) {
        switch error {
        case .httpURLResponseError(let statusCode?, _):
            self = Self.map(statusCode: statusCode.rawValue)
        case .jhipsterError(let error):
            guard let status = error.status else { return nil }
            self = Self.map(statusCode: status)
        default:
            return nil
        }
    }

    static func map(statusCode: Int) -> Self {
        statusCode == 401 || statusCode == 403 ? .denied : .http(statusCode)
    }
}
