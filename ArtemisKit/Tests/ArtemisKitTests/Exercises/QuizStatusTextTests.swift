import Foundation
import SharedModels
import XCTest
@testable import CourseView

/// The status of a quiz in the list of exercises, which knows neither the quiz mode nor whether the quiz is open.
@MainActor
final class QuizStatusTextTests: XCTestCase {
    private func status(participation: String? = nil, length: SubmissionResultStatusView.TextLength = .full) throws -> [String] {
        let participations = participation.map { ", \"studentParticipations\": [\($0)]" } ?? ""
        let json = """
        {"type": "quiz", "id": 1, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY", "quizEnded": false\(participations)}
        """
        let exercise = try JSONDecoder().decode(Exercise.self, from: Data(json.utf8))
        return SubmissionResultStatusView(exercise: exercise, length: length).text
    }

    private func participation(submitted: Bool) -> String {
        """
        {"type": "student", "id": 2, "initializationState": "INITIALIZED",
         "submissions": [{"submissionExerciseType": "quiz", "id": 3, "submitted": \(submitted)}]}
        """
    }

    func testAQuizWithoutParticipationIsNotCalledInactive() throws {
        XCTAssertEqual(try status(), ["Not yet started"])
        XCTAssertEqual(try status(length: .short), ["Not yet started"])
    }

    func testASubmittedQuizIsSubmittedWhileItIsStillRunning() throws {
        let submitted = participation(submitted: true)

        XCTAssertEqual(try status(participation: submitted), [String(localized: .userSubmitted)])
        XCTAssertEqual(try status(participation: submitted, length: .short), [String(localized: .userSubmittedShort)])
    }

    func testAStartedQuizIsBeingTaken() throws {
        XCTAssertEqual(try status(participation: participation(submitted: false)), [String(localized: .userParticipating)])
    }
}
