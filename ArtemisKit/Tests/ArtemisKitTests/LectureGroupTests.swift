import Foundation
import SharedModels
import XCTest
@testable import CourseView

final class LectureGroupTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private func lecture(id: Int, title: String = "Lecture", start: Date? = nil, end: Date? = nil) throws -> Lecture {
        var fields: [String: Any] = ["id": id, "title": title]
        fields["startDate"] = start?.timeIntervalSinceReferenceDate
        fields["endDate"] = end?.timeIntervalSinceReferenceDate
        return try JSONDecoder().decode(Lecture.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    private func groupType(start: Date?, end: Date?) throws -> LectureGroup.GroupType {
        LectureGroup.GroupType(of: try lecture(id: 1, start: start, end: end), at: now)
    }

    func testLectureWithoutAnEndIsCurrentForAWeekAndPastAfterwards() throws {
        XCTAssertEqual(try groupType(start: now - 2 * day, end: nil), .current)
        XCTAssertEqual(try groupType(start: now - 9 * day, end: nil), .past)
        XCTAssertEqual(try groupType(start: now + day, end: nil), .future)
    }

    func testEndDecidesWhetherALectureIsOver() throws {
        XCTAssertEqual(try groupType(start: now - 20 * day, end: now + day), .current)
        XCTAssertEqual(try groupType(start: now - 2 * day, end: now - day), .past)
    }

    func testOnlyALectureWithoutDatesHasNoDate() throws {
        XCTAssertEqual(try groupType(start: nil, end: nil), .noDate)
        XCTAssertEqual(try groupType(start: nil, end: now - day), .past)
    }

    func testLecturesOfAGroupAreSortedByTheLatestDateFirst() throws {
        let lectures = [
            try lecture(id: 1, title: "A", start: now - 30 * day),
            try lecture(id: 2, title: "B", start: now - 21 * day, end: now - 20 * day),
            try lecture(id: 3, title: "C", start: now - 10 * day)
        ]

        let groups = LectureGroup.groups(of: lectures, at: now)

        XCTAssertEqual(groups.map(\.type), [.past])
        XCTAssertEqual(groups.first?.lectures.map(\.id), [3, 2, 1])
    }

    func testLectureWithoutAnEndIsListedInTheWeekOfItsStart() throws {
        let start = now - 30 * day
        let group = LectureGroup(type: .past, lectures: [try lecture(id: 1, start: start)])

        let week = try XCTUnwrap(group.weeklyLectures.first?.id)

        XCTAssertEqual(week.startOfWeek, Calendar.current.dateInterval(of: .weekOfYear, for: start)?.start)
    }

    /// The first and the last days of a year can belong to a week of the other year, depending on the region.
    func testWeekAroundNewYearContainsItsLectures() throws {
        let calendar = Calendar.current
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12)))
        for offset in 0..<21 {
            let end = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: start))
            let group = LectureGroup(type: .past, lectures: [try lecture(id: 1, start: end, end: end)])

            let week = try XCTUnwrap(group.weeklyLectures.first?.id)

            XCTAssertEqual(week.startOfWeek, calendar.dateInterval(of: .weekOfYear, for: end)?.start, "\(end)")
        }
    }
}
