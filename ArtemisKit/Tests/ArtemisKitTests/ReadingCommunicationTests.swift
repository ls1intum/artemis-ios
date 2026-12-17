import XCTest
@testable import Navigation

/// The user reads a conversation while it or one of its threads is on screen, as in the web client. The list of
/// conversations learns from the visibility revision that a conversation has come into view again.
@MainActor
final class ReadingCommunicationTests: XCTestCase {

    private func waitUntil(_ description: String,
                           file: StaticString = #filePath,
                           line: UInt = #line,
                           _ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while !condition() {
            guard clock.now < deadline else {
                XCTFail("Timed out waiting until \(description)", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func testAThreadOnScreenMeansItsConversationIsRead() async throws {
        let navigation = NavigationController()
        let report = Task { await navigation.show(.thread(conversationId: 462, postId: 9)) }
        defer { report.cancel() }

        try await waitUntil("the thread is visible") { navigation.isReading(conversationId: 462) }
        XCTAssertFalse(navigation.isReading(conversationId: 275))
    }

    func testLectureMediaCoversTheConversation() async throws {
        let navigation = NavigationController()
        let report = Task { await navigation.show(.conversation(id: 462)) }
        defer { report.cancel() }
        try await waitUntil("the conversation is visible") { navigation.isReading(conversationId: 462) }

        navigation.lectureMediaPath = [LectureMediaPath(courseId: 3, lectureId: 5)]

        XCTAssertFalse(navigation.isReading(conversationId: 462))
    }

    func testShowingAConversationChangesTheVisibilityRevision() async throws {
        let navigation = NavigationController()
        let before = navigation.visibilityRevision
        let report = Task { await navigation.show(.conversation(id: 462)) }
        defer { report.cancel() }

        try await waitUntil("the revision changed") { navigation.visibilityRevision != before }
    }

    func testClosingLectureMediaChangesTheVisibilityRevision() {
        let navigation = NavigationController()
        navigation.lectureMediaPath = [LectureMediaPath(courseId: 3, lectureId: 5)]
        let covered = navigation.visibilityRevision

        navigation.lectureMediaPath = []
        let uncovered = navigation.visibilityRevision
        navigation.lectureMediaPath = []

        XCTAssertNotEqual(uncovered, covered, "The conversation below the lecture media is on screen again")
        XCTAssertEqual(navigation.visibilityRevision, uncovered, "Nothing came into view")
    }
}
