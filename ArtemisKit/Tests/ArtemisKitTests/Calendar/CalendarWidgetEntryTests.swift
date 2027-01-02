import SharedModels
import XCTest
@testable import Calendar

@MainActor
final class CalendarWidgetEntryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The server sends up to four events per exercise. They have the same type and differ only in the prefix of the title.
    func testOnlyTheDueDateOfAnExerciseIsUpcoming() {
        for type in [DTO.CalendarEventType.fileUploadExercise, .modelingExercise, .programmingExercise, .quizExercise, .textExercise] {
            let entry = entry([
                event(type, "Release: Lorem", inHours: 1),
                event(type, "Start: Lorem", inHours: 2),
                event(type, "Due: Lorem", inHours: 3),
                event(type, "Assessment due: Lorem", inHours: 4)
            ])

            XCTAssertEqual(entry.upcomingEvents.map(\.title), ["Due: Lorem"], "\(type)")
        }
    }

    /// A synchronized quiz is one event from its start to its end, without a prefix.
    func testASynchronizedQuizIsUpcoming() {
        let entry = entry([event(.quizExercise, "Lorem", inHours: 1, duration: 600)])

        XCTAssertEqual(entry.upcomingEvents.map(\.title), ["Lorem"])
    }

    /// The small widget shows the first upcoming event.
    func testAReleaseDoesNotHideTheNextLecture() {
        let entry = entry([
            event(.textExercise, "Release: Lorem", inHours: 1),
            event(.lecture, "Ipsum", inHours: 2, duration: 3600)
        ])

        XCTAssertEqual(SmallWidgetView(events: entry.upcomingEvents).nextEvent?.title, "Ipsum")
    }

    func testReleasesAloneLeaveNothingUpcoming() {
        let entry = entry([event(.textExercise, "Release: Lorem", inHours: 1)])

        XCTAssertTrue(entry.upcomingEvents.isEmpty)
    }

    func testTheDueViewShowsTheTitleWithoutItsPrefix() {
        let entry = entry([event(.textExercise, "Due: Lorem", inHours: 1)])

        XCTAssertEqual(WidgetDueSoonView(events: entry.upcomingEvents).events.map(\.title), ["Lorem"])
    }

    func testExamsAndPastEventsAreNotUpcoming() {
        let entry = entry([
            event(.exam, "Lorem", inHours: 1),
            event(.textExercise, "Due: Ipsum", inHours: -1),
            event(.lecture, "Dolor", inHours: -1, duration: 7200)
        ])

        XCTAssertEqual(entry.upcomingEvents.map(\.title), ["Dolor"])
    }

    private func entry(_ events: [DTO.CalendarEvent]) -> CalendarWidgetEntry {
        CalendarWidgetEntry(date: now, needsConfiguration: false, calendarEvents: events)
    }

    private func event(_ type: DTO.CalendarEventType, _ title: String, inHours hours: Double, duration: TimeInterval? = nil) -> DTO.CalendarEvent {
        let start = now.addingTimeInterval(hours * 3600)
        return DTO.CalendarEvent(_type: type, title: title, startDate: start, endDate: duration.map(start.addingTimeInterval))
    }
}
