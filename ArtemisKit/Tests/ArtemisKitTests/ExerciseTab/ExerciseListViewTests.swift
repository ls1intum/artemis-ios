import Common
import SharedModels
import XCTest
@testable import CourseView

@MainActor
final class ExerciseListViewTests: XCTestCase {
    private func listView(dueDates: [Date], individualDueDates: [Int: Date] = [:]) throws -> ExerciseListView {
        let exercises = dueDates.enumerated().map { id, dueDate in
            let participation = individualDueDates[id].map {
                #", "studentParticipations": [{"type": "student", "id": 20, "testRun": false, "individualDueDate": \#($0.timeIntervalSince1970)}]"#
            } ?? ""
            return #"""
            {"type": "text", "id": \#(id), "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY",
             "dueDate": \#(dueDate.timeIntervalSince1970)\#(participation)}
            """#
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let overview = try decoder.decode(CourseExercisesForOverviewDTO.self, from: Data(#"{"exercises": [\#(exercises.joined(separator: ","))]}"#.utf8))
        let model = CourseViewModel(course: CourseForOverviewDTO(course: Course(id: 1, courseInformationSharingConfiguration: .disabled)),
                                    availableTabs: CourseAvailableTabsDTO())
        model.exercisesOverview = .done(response: overview)
        return ExerciseListView(viewModel: model)
    }

    func testWeekAroundNewYearIsTheWeekOfTheDueDate() throws {
        // 30 December 2025, noon UTC. Its week already belongs to 2026.
        let dueDate = Date(timeIntervalSince1970: 1_767_096_000)

        let week = try XCTUnwrap(try listView(dueDates: [dueDate]).exerciseGroups.0.first?.weeklyExercises.first?.id)

        XCTAssertEqual(week.startOfWeek, Calendar.current.dateInterval(of: .weekOfYear, for: dueDate)?.start)
    }

    func testCurrentCountContainsTheExercisesThatAreDueSoon() throws {
        let day: TimeInterval = 86_400
        let dueSoon = [1, 2].map { Date.now.addingTimeInterval($0 * day) }
        let current = [10, 11, 12].map { Date.now.addingTimeInterval($0 * day) }

        let info = try listView(dueDates: dueSoon + current).exerciseGroups.1

        XCTAssertEqual(info.currentDueCount, 5)
    }

    func testExerciseWithAnExtensionIsListedByTheDueDateOfTheStudent() throws {
        let day: TimeInterval = 86_400
        let past = Date.now.addingTimeInterval(-10 * day)
        let extended = Date.now.addingTimeInterval(20 * day)
        let current = Date.now.addingTimeInterval(10 * day)

        let (groups, info) = try listView(dueDates: [current, past], individualDueDates: [1: extended]).exerciseGroups

        XCTAssertEqual(groups.map(\.type), [.current])
        XCTAssertEqual(info.pastCount, 0)
        XCTAssertEqual(groups.first?.exercises.map(\.id), [1, 0], "The latest due date comes first")
        XCTAssertEqual(groups.first?.weeklyExercises.first?.id.startOfWeek, Calendar.current.dateInterval(of: .weekOfYear, for: extended)?.start)
    }
}
