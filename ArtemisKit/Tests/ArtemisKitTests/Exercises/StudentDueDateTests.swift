import SharedModels
import XCTest
@testable import CourseView

final class StudentDueDateTests: XCTestCase {
    private func exercise(dueDate: String?, individualDueDate: String?) throws -> Exercise {
        let due = dueDate.map { #", "dueDate": "\#($0)""# } ?? ""
        let individual = individualDueDate.map { #", "individualDueDate": "\#($0)""# } ?? ""
        let json = #"""
        {"type": "text", "id": 10, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY"\#(due),
         "studentParticipations": [{"type": "student", "id": 20, "testRun": false\#(individual)}]}
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Exercise.self, from: Data(json.utf8))
    }

    func testIndividualDueDateReplacesTheOneOfTheExercise() throws {
        let exercise = try exercise(dueDate: "2001-01-01T00:00:00Z", individualDueDate: "2001-01-08T00:00:00Z")

        XCTAssertEqual(exercise.studentDueDate, Date(timeIntervalSinceReferenceDate: 7 * 86_400))
    }

    func testDueDateOfTheExerciseAppliesWithoutAnIndividualOne() throws {
        let exercise = try exercise(dueDate: "2001-01-01T00:00:00Z", individualDueDate: nil)

        XCTAssertEqual(exercise.studentDueDate, Date(timeIntervalSinceReferenceDate: 0))
    }

    func testExerciseWithoutDueDateHasNoIndividualOne() throws {
        let exercise = try exercise(dueDate: nil, individualDueDate: "2001-01-08T00:00:00Z")

        XCTAssertNil(exercise.studentDueDate)
    }
}
