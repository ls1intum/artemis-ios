import SharedModels
import XCTest
@testable import CourseView

@MainActor
final class SubmissionResultStatusViewTests: XCTestCase {
    private let past = "2001-01-01T00:00:00Z"
    private let future = "4001-01-01T00:00:00Z"

    private func exercise(type: String, dueDate: String, participation: String) throws -> Exercise {
        let participationType = type == "programming" ? "programming" : "student"
        let json = #"""
        {"type": "\#(type)", "id": 10, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY", "assessmentType": "AUTOMATIC", "dueDate": "\#(dueDate)",
         "studentParticipations": [{"type": "\#(participationType)", "id": 20, "testRun": false, \#(participation)}]}
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Exercise.self, from: Data(json.utf8))
    }

    private func badge(submission: String, result: String) throws -> SubmissionResultView {
        let exercise = try exercise(
            type: "programming", dueDate: past,
            participation: #"""
            "initializationState": "INITIALIZED",
            "submissions": [{"submissionExerciseType": "programming", "id": 30, \#(submission)
              "results": [{"id": 40, "rated": true, "completionDate": "\#(past)", \#(result)}]}]
            """#)
        let status = SubmissionResultStatusView(exercise: exercise)
        return SubmissionResultView(exercise: exercise, participation: try XCTUnwrap(status.studentParticipation), result: try XCTUnwrap(status.result),
                                    missingResultInfo: .noInformation, isBuilding: false, short: true, scorePrecision: 1)
    }

    func testFinishedTextExerciseWithoutSubmissionsInTheOverviewIsSubmitted() throws {
        let exercise = try exercise(type: "text", dueDate: past, participation: #""initializationState": "FINISHED""#)

        XCTAssertEqual(SubmissionResultStatusView(exercise: exercise).text, [String(localized: .userSubmitted)])
        XCTAssertEqual(SubmissionResultStatusView(exercise: exercise, length: .short).text, [String(localized: .userSubmittedShort)])
    }

    func testStartedTextExerciseWithoutSubmissionsIsNotSubmittedAfterTheDueDate() throws {
        let exercise = try exercise(type: "text", dueDate: past, participation: #""initializationState": "INITIALIZED""#)

        XCTAssertEqual(SubmissionResultStatusView(exercise: exercise).text, [String(localized: .exerciseNotSubmitted)])
    }

    func testStartedTextExerciseShowsAPlaceholderBeforeTheDueDate() throws {
        let exercise = try exercise(type: "text", dueDate: future, participation: #""initializationState": "INITIALIZED""#)

        XCTAssertEqual(SubmissionResultStatusView(exercise: exercise).text, ["–"])
        XCTAssertEqual(SubmissionResultStatusView(exercise: exercise, length: .short).text, ["–"])
    }

    func testStartedProgrammingExerciseHasNoGradedResultBeforeTheDueDate() throws {
        let exercise = try exercise(type: "programming", dueDate: future, participation: #""initializationState": "INITIALIZED""#)

        XCTAssertEqual(SubmissionResultStatusView(exercise: exercise).text, [String(localized: .noGradedResult)])
        XCTAssertEqual(SubmissionResultStatusView(exercise: exercise, length: .short).text, [String(localized: .noGradedResult)])
    }

    func testFailedBuildIsNamedInTheResult() throws {
        let badge = try badge(submission: #""buildFailed": true, "#, result: #""assessmentType": "AUTOMATIC", "score": 0"#)

        XCTAssertEqual(badge.score, String(localized: .programmingShort("0", String(localized: .buildFailed))))
        XCTAssertEqual(badge.result?.isBuildFailedAndResultIsAutomatic, true)
    }

    func testBuildWithoutTestsIsNamedInTheResult() throws {
        let badge = try badge(submission: "", result: #""assessmentType": "AUTOMATIC", "score": 100"#)

        XCTAssertEqual(badge.score, String(localized: .programmingShort("100", String(localized: .buildSuccessfulNoTests))))
    }

    func testManualResultWithoutTestsIsNotDescribedAsABuild() throws {
        let badge = try badge(submission: "", result: #""assessmentType": "MANUAL", "score": 80"#)

        XCTAssertEqual(badge.score, String(localized: .programmingShort("80", String(localized: .manualResult))))
    }
}
