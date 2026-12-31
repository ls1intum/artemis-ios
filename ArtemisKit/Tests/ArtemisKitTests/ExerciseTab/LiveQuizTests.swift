import Foundation
import SharedModels
import XCTest
@testable import CourseView

/// The exercise list marks a quiz as live while it is running.
final class LiveQuizTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func quiz(started: Bool = true, dueIn: TimeInterval? = 60, releasedIn: TimeInterval? = nil, ended: Bool? = nil) throws -> Exercise {
        var quiz = QuizExercise(id: 1)
        quiz.quizBatches = [try JSONDecoder().decode(QuizBatch.self, from: Data(#"{"started":\#(started)}"#.utf8))]
        quiz.dueDate = dueIn.map(now.addingTimeInterval)
        quiz.releaseDate = releasedIn.map(now.addingTimeInterval)
        quiz.quizEnded = ended
        return .quiz(exercise: quiz)
    }

    func testAStartedQuizIsLiveUntilItsDueDate() throws {
        XCTAssertEqual(try quiz().liveQuizEnd(at: now), now.addingTimeInterval(60))
        XCTAssertNil(try quiz(dueIn: 0).liveQuizEnd(at: now))
    }

    func testAStartedQuizWithoutADueDateStaysLive() throws {
        XCTAssertEqual(try quiz(dueIn: nil).liveQuizEnd(at: now), .distantFuture)
    }

    func testAQuizIsNotLiveBeforeItStartsOrAfterItEnded() throws {
        XCTAssertNil(try quiz(started: false).liveQuizEnd(at: now))
        XCTAssertNil(try quiz(releasedIn: 10).liveQuizEnd(at: now))
        XCTAssertNil(try quiz(ended: true).liveQuizEnd(at: now))
    }

    func testABatchEndsAfterTheDurationOfTheQuiz() throws {
        let start = now.addingTimeInterval(-30)
        var quiz = QuizExercise(id: 1)
        quiz.duration = 60
        quiz.quizBatches = [try JSONDecoder().decode(QuizBatch.self, from: Data(#"{"started":true}"#.utf8))]
        quiz.quizBatches?[0].startTime = start

        XCTAssertEqual(Exercise.quiz(exercise: quiz).liveQuizEnd(at: now), start.addingTimeInterval(60))
        XCTAssertNil(Exercise.quiz(exercise: quiz).liveQuizEnd(at: start.addingTimeInterval(60)))

        quiz.quizBatches?[0].ended = true
        XCTAssertNil(Exercise.quiz(exercise: quiz).liveQuizEnd(at: now))
    }

    func testOtherExercisesAreNeverLive() {
        XCTAssertNil(Exercise.text(exercise: TextExercise(id: 1)).liveQuizEnd(at: now))
    }
}
