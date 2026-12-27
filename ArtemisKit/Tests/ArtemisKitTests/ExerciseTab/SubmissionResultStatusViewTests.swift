import DesignLibrary
import SharedModels
import SwiftUI
import XCTest
@testable import CourseView

@MainActor
final class SubmissionResultStatusViewTests: XCTestCase {
    private let past = "2001-01-01T00:00:00Z"
    private let future = "4001-01-01T00:00:00Z"

    private func exercise(type: String, dueDate: String, assessment: String = "AUTOMATIC", participation: String) throws -> Exercise {
        let participationType = type == "programming" ? "programming" : "student"
        let json = #"""
        {"type": "\#(type)", "id": 10, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY", "assessmentType": "\#(assessment)", "dueDate": "\#(dueDate)",
         "studentParticipations": [{"type": "\#(participationType)", "id": 20, "testRun": false, \#(participation)}]}
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Exercise.self, from: Data(json.utf8))
    }

    private func badge(submission: String, result: String, completionDate: String? = nil, exerciseAssessment: String = "AUTOMATIC") throws -> SubmissionResultView {
        let exercise = try exercise(
            type: "programming", dueDate: past, assessment: exerciseAssessment,
            participation: #"""
            "initializationState": "INITIALIZED",
            "submissions": [{"submissionExerciseType": "programming", "id": 30, \#(submission)
              "results": [{"id": 40, "rated": true, "completionDate": "\#(completionDate ?? past)", \#(result)}]}]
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

    func testStartedTextExerciseWithAnExtensionIsNotCalledNotSubmitted() throws {
        let exercise = try exercise(type: "text", dueDate: past,
                                    participation: #""initializationState": "INITIALIZED", "individualDueDate": "\#(future)""#)

        XCTAssertEqual(SubmissionResultStatusView(exercise: exercise).text, ["–"])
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

    private func assertIcon(_ iconName: String, color: Color, of badge: SubmissionResultView, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(badge.templateStatus.getIconName(result: badge.result, assessmentState: badge.presentationState), iconName, file: file, line: line)
        XCTAssertEqual(badge.templateStatus.getColor(for: badge.result, assessmentState: badge.presentationState), color, file: file, line: line)
    }

    func testFinishedAIFeedbackHasAMutedCheckmark() throws {
        let badge = try badge(submission: "", result: #""assessmentType": "AUTOMATIC_ATHENA", "successful": true, "score": 40, "testCaseCount": 5"#)

        assertIcon("circle-check-solid", color: Color.Artemis.resultPendingColor, of: badge)
    }

    func testAIFeedbackInProgressHasTheProgressIcon() throws {
        let badge = try badge(submission: "", result: #""assessmentType": "AUTOMATIC_ATHENA""#, completionDate: future)

        assertIcon("circle-notch-solid", color: Color.Artemis.artemisBlue, of: badge)
    }

    func testFailedAIFeedbackHasARedCross() throws {
        let badge = try badge(submission: "", result: #""assessmentType": "AUTOMATIC_ATHENA", "successful": false"#)

        assertIcon("circle-xmark-solid", color: Color.Artemis.resultFailedColor, of: badge)
    }

    func testTimedOutAIFeedbackHasAMutedQuestionMark() throws {
        let badge = try badge(submission: "", result: #""assessmentType": "AUTOMATIC_ATHENA""#)

        assertIcon("circle-question-solid", color: Color.Artemis.resultPendingColor, of: badge)
    }

    func testPreliminaryBuildResultKeepsTheMutedQuestionMark() throws {
        let badge = try badge(submission: "", result: #""assessmentType": "AUTOMATIC", "successful": true, "score": 100, "testCaseCount": 5"#,
                              exerciseAssessment: "SEMI_AUTOMATIC")

        assertIcon("circle-question-solid", color: Color.Artemis.resultPendingColor, of: badge)
    }

    func testManualResultWithoutTestsIsNotDescribedAsABuild() throws {
        let badge = try badge(submission: "", result: #""assessmentType": "MANUAL", "score": 80"#)

        XCTAssertEqual(badge.score, String(localized: .programmingShort("80", String(localized: .manualResult))))
    }
}
