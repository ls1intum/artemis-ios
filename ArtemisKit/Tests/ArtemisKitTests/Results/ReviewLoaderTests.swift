import SharedModels
import XCTest
@testable import CourseView

final class ReviewLoaderTests: XCTestCase {
    private let reference = ReviewReference(courseID: 1, exerciseID: 2, participationID: 3, submissionID: 4, resultID: 5)

    func testTextReviewFetchesExactResultAndNeverUsesNewerDraft() async throws {
        let service = ReviewServiceFixture(payloads: [
            "/api/exercise/exercises/2/details": #"{"exercise":{"id":2,"type":"text","course":{"id":1,"accuracyOfScores":2}}}"#,
            "/api/text/participations/3/text-editor?resultId=5": #"{"id":3,"submissions":[{"id":9,"text":"draft"},{"id":4,"text":"assessed","results":[{"id":5,"score":0}]}]}"#,
            "/api/assessment/participations/3/results/5/details": "[]"
        ])
        let document = try await service.loadReview(reference)
        XCTAssertEqual(document.submission.text, "assessed")
        XCTAssertEqual(document.result.score, 0)
        XCTAssertEqual(document.exercise.course?.accuracyOfScores, 2)
    }

    func testAuthorizedAthenaModelUsesHistoryWithoutManualAssessmentEndpoint() async throws {
        let service = ReviewServiceFixture(payloads: [
            "/api/exercise/exercises/2/details": #"{"exercise":{"id":2,"type":"modeling","course":{"id":1}}}"#,
            "/api/modeling/participations/3/submissions-with-results": #"""
            [{"id":4,"model":"{}","results":[{"id":5,"assessmentType":"AUTOMATIC_ATHENA","successful":true,"feedbacks":[{"detailText":"Released AI comment"}]}]}]
            """#
        ])
        let document = try await service.loadReview(reference)
        XCTAssertEqual(document.feedback.first?.message, "Released AI comment")
        XCTAssertTrue(document.preliminary)
    }

    func testResultOfAnotherExerciseIsRejected() async {
        let service = ReviewServiceFixture(payloads: [
            "/api/exercise/exercises/2/details": #"{"exercise":{"id":2,"type":"text","course":{"id":99}}}"#
        ])
        do {
            _ = try await service.loadReview(reference)
            XCTFail("A result of another course was displayed")
        } catch {
            XCTAssertEqual(error as? ReviewError, .identity)
        }
    }

    func testMissingResultIsReportedAsNotFound() async {
        let service = ReviewServiceFixture()
        do {
            _ = try await service.loadReview(reference)
            XCTFail("An unavailable result returned a document")
        } catch {
            XCTAssertEqual(error as? ReviewError, .http(404))
        }
    }

    func testScorePrecisionComesFromTheCourseAndStaysInBounds() async throws {
        let service = ReviewServiceFixture(payloads: ["/api/course/courses/7/for-overview": #"{"id":7,"accuracyOfScores":2}"#,
                                                      "/api/course/courses/8/for-overview": #"{"id":8,"accuracyOfScores":42}"#,
                                                      "/api/course/courses/9/for-overview": #"{"id":9}"#,
                                                      "/api/course/courses/10/for-overview": #"{"id":11}"#])
        let precisions = [try await service.getScorePrecision(courseId: 7),
                          try await service.getScorePrecision(courseId: 8),
                          try await service.getScorePrecision(courseId: 9)]
        XCTAssertEqual(precisions, [2, 10, 1])
        do {
            _ = try await service.getScorePrecision(courseId: 10)
            XCTFail("The score settings of another course were used")
        } catch {
            XCTAssertEqual(error as? ReviewError, .identity)
        }
    }
}
