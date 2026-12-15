import SwiftUI
import XCTest
@testable import Navigation

@MainActor
final class NavigationControllerTests: XCTestCase {
    func testSameCourseConversationLinkClearsCoveringExercise() {
        let course = CoursePath(id: 3)
        let navigation = NavigationController()
        navigation.selectedCourse = course
        navigation.outerPath.append(ExercisePath(id: 9, coursePath: course))

        navigation.goToCourseConversation(courseId: 3, conversationId: 275)

        XCTAssertTrue(navigation.outerPath.isEmpty, "The exercise must not cover the conversation")
        XCTAssertEqual(navigation.selectedCourse, course, "The open course is kept instead of being loaded again")
        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 275)
    }

    func testSameCourseNavigationClearsLectureMediaPages() {
        let navigation = NavigationController()
        navigation.openLectureMedia(courseId: 3, lectureId: 1, target: .init(unitId: 8))

        navigation.goToCourse(id: 3)

        XCTAssertTrue(navigation.lectureMediaPath.isEmpty, "A lecture media page must not cover the course")
        XCTAssertEqual(navigation.selectedCourse?.id, 3)
    }

    func testExerciseLinkInSameCourseResetsTabPath() {
        let course = CoursePath(id: 3)
        let navigation = NavigationController()
        navigation.selectedCourse = course
        navigation.tabPath.append(ConversationPath(id: 462, coursePath: course))

        navigation.goToExercise(courseId: 3, exerciseId: 9)

        XCTAssertTrue(navigation.tabPath.isEmpty, "A screen of another tab must not stay pushed above the exercise")
        XCTAssertEqual((navigation.selectedPath as? ExercisePath)?.id, 9)
    }
}
