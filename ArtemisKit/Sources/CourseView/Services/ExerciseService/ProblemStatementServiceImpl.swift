//
//  ProblemStatementServiceImpl.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.04.26.
//

import APIClient
import Common

struct ProblemStatementServiceImpl: ProblemStatementService {
    let client = APIClient()

    struct GetTestResultsRequest: APIRequest {
        typealias Response = [TestFeedback]

        let participationId: Int
        let resultId: Int

        var method: HTTPMethod { .get }

        var resourceName: String {
            "api/assessment/participations/\(participationId)/results/\(resultId)/details"
        }
    }

    /// The part of a feedback that tells the outcome of a test. Other feedback has no test case.
    struct TestFeedback: Decodable {
        struct TestCase: Decodable {
            let id: Int?
            let testName: String?
        }

        let positive: Bool?
        let testCase: TestCase?

        var testResult: ProblemStatementTestResult? {
            guard let positive, let testId = testCase?.id else { return nil }
            return ProblemStatementTestResult(testId: testId, testName: testCase?.testName ?? "", passed: positive)
        }
    }

    func getTestResults(participationId: Int, resultId: Int) async -> DataState<[ProblemStatementTestResult]> {
        let result = await client.sendRequest(GetTestResultsRequest(participationId: participationId, resultId: resultId))

        switch result {
        case let .success((response, _)):
            return .done(response: response.compactMap(\.testResult))
        case let .failure(error):
            return .failure(error: UserFacingError(error: error))
        }
    }

    struct GetRenderedProblemStatementRequest: APIRequest {
        typealias Response = RenderedProblemStatement

        /// The server rejects a request with more test results.
        static let maximumTestResults = 100

        let markdown: String
        /// Without test results, the server marks the tasks as having no result.
        let testResults: [ProblemStatementTestResult]?
        let locale = "en"
        let darkMode: Bool
        let includeJs = false
        let includeCss = true
        /// The page that shows the problem statement is not signed in, so it could not load the images itself.
        let inlineImages = true

        init(markdown: String, testResults: [ProblemStatementTestResult], darkMode: Bool) {
            self.markdown = markdown
            self.testResults = Self.testResults(testResults, referencedIn: markdown)
            self.darkMode = darkMode
        }

        /// Keeps one result for each test that `markdown` refers to. A part of them would show tests that ran as not
        /// executed, so too many results are left out as a whole.
        private static func testResults(_ testResults: [ProblemStatementTestResult], referencedIn markdown: String) -> [ProblemStatementTestResult]? {
            var missingIds = Set(markdown.matches(of: /<testid>(\d+)<\/testid>/).compactMap { Int($0.output.1) })
            let referenced = testResults.filter { missingIds.remove($0.testId) != nil }
            return referenced.isEmpty || referenced.count > maximumTestResults ? nil : referenced
        }

        var method: HTTPMethod { .query }

        var resourceName: String {
            "api/exercise/problem-statement/render"
        }
    }

    struct RenderedProblemStatement: Codable {
        let html: String?
    }

    func getRenderedProblemStatement(for markdown: String, testResults: [ProblemStatementTestResult], darkMode: Bool) async -> DataState<String> {
        let result = await client.sendRequest(GetRenderedProblemStatementRequest(markdown: markdown, testResults: testResults, darkMode: darkMode))

        switch result {
        case let .success((response, _)):
            return .done(response: response.html ?? "")
        case let .failure(error):
            return .failure(error: UserFacingError(error: error))
        }
    }
}
