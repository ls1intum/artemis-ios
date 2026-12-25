@testable import CourseView
import Foundation
import XCTest

@MainActor
final class QuizDurationTests: XCTestCase {
    func testDurationIsShownInMinutesAndSeconds() {
        let format = ExerciseOverviewChipsRow.durationFormat.locale(Locale(identifier: "en_US"))

        XCTAssertEqual(Duration.seconds(200).formatted(format), "3 minutes, 20 seconds")
        XCTAssertEqual(Duration.seconds(600).formatted(format), "10 minutes")
        XCTAssertEqual(Duration.seconds(7200).formatted(format), "120 minutes")
        XCTAssertEqual(Duration.seconds(45).formatted(format), "45 seconds")
    }
}
