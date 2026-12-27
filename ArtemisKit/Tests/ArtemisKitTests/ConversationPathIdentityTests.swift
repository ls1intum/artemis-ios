import SharedModels
import SwiftUI
import XCTest
@testable import Navigation

/// A notification opens a conversation by its id only, while the conversation list tags its rows with the loaded
/// conversation and course. On iPad and Mac the list then highlighted no row, because the two paths were never equal.
final class ConversationPathIdentityTests: XCTestCase {
    private func row(_ id: Int64, courseId: Int = 3, filterToUnresolved: Bool = false, unread: Int = 0,
                     favorite: Bool = false, hidden: Bool = false,
                     tabs: CourseAvailableTabsDTO = CourseAvailableTabsDTO()) -> ConversationPath {
        var channel = Channel(id: id)
        channel.unreadMessagesCount = unread
        channel.isFavorite = favorite
        channel.isHidden = hidden
        let course = CourseForOverviewDTO(course: Course(id: courseId, courseInformationSharingConfiguration: .communicationAndMessaging))
        return ConversationPath(conversation: Conversation(conversation: channel)!,
                                coursePath: CoursePath(course: course, tabs: tabs),
                                filterToUnresolved: filterToUnresolved)
    }

    private func link(_ id: Int64, courseId: Int = 3) -> ConversationPath {
        ConversationPath(id: id, coursePath: CoursePath(id: courseId))
    }

    func testLinkEqualsTheRowOfTheSameConversation() {
        XCTAssertEqual(link(275), row(275))
        XCTAssertEqual(link(275).hashValue, row(275).hashValue)
        XCTAssertTrue(Set([row(275)]).contains(link(275)), "The list selection finds the row of the link")
    }

    func testLoadedStateOfTheConversationDoesNotChangeItsIdentity() {
        let rows = [
            row(275, unread: 4),
            row(275, favorite: true),
            row(275, hidden: true),
            row(275, tabs: CourseAvailableTabsDTO(lectures: false, faq: false))
        ]

        for changed in rows {
            XCTAssertEqual(changed, row(275))
            XCTAssertEqual(changed.hashValue, row(275).hashValue)
        }
    }

    func testNavigationPathsWithTheSameConversationAreEqual() {
        var linked = NavigationPath()
        linked.append(link(275))
        var listed = NavigationPath()
        listed.append(row(275, unread: 2))

        XCTAssertEqual(linked, listed)
    }

    func testOtherConversationCourseOrFilterIsAnotherPath() {
        XCTAssertNotEqual(link(275), row(276))
        XCTAssertNotEqual(link(275), row(275, courseId: 4))
        XCTAssertNotEqual(link(275), row(275, filterToUnresolved: true), "The unresolved filter opens other messages")
    }
}
