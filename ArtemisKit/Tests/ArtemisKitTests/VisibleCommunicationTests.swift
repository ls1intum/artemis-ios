import SwiftUI
import XCTest
@testable import Navigation

@Observable
private final class Stack {
    var path: [Int64] = []
}

@Observable
private final class SceneState {
    var phase = ScenePhase.active
}

/// Banners are hidden only for the conversation or thread that is really on screen in an active scene, never for one
/// that is merely selected, covered by a pushed screen or lecture media, or shown in an inactive scene.
@MainActor
final class VisibleCommunicationTests: XCTestCase {

    private struct ConversationWithThreads: View {
        @Bindable var stack: Stack

        var body: some View {
            NavigationStack(path: $stack.path) {
                Text(verbatim: "Conversation")
                    .reportsVisibleCommunication(.conversation(id: 462))
                    .navigationDestination(for: Int64.self) { postId in
                        Text(verbatim: "Thread")
                            .reportsVisibleCommunication(.thread(conversationId: 462, postId: postId))
                    }
            }
        }
    }

    /// Changes only the scene phase, so the reporter keeps its identity and its task is not ended by a new view.
    private struct ConversationInScene: View {
        let scene: SceneState

        var body: some View {
            Text(verbatim: "Conversation")
                .reportsVisibleCommunication(.conversation(id: 462))
                .environment(\.scenePhase, scene.phase)
        }
    }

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

    private func host(_ view: some View) throws -> (UIHostingController<AnyView>, UIWindow) {
        let controller = UIHostingController(rootView: AnyView(view))
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        addTeardownBlock {
            window.isHidden = true
            window.rootViewController = nil
        }
        return (controller, window)
    }

    func testShowCountsAsVisibleUntilCancelled() async throws {
        let navigation = NavigationController()
        let report = Task { await navigation.show(.conversation(id: 462)) }
        try await waitUntil("the conversation is visible") { navigation.isShowing(.conversation(id: 462)) }
        XCTAssertFalse(navigation.isShowing(.conversation(id: 275)))
        report.cancel()
        await report.value
        XCTAssertFalse(navigation.isShowing(.conversation(id: 462)))
    }

    func testEndingOneOfTwoReportsKeepsTheConversationVisible() async throws {
        let navigation = NavigationController()
        let first = Task { await navigation.show(.conversation(id: 462)) }
        let second = Task { await navigation.show(.conversation(id: 462)) }
        defer { second.cancel() }
        try await waitUntil("both reports started") { navigation.visibleCommunications.count == 2 }
        first.cancel()
        await first.value
        XCTAssertTrue(navigation.isShowing(.conversation(id: 462)))
    }

    func testSelectedConversationIsNotVisibleByItself() {
        let navigation = NavigationController()
        navigation.goToCourseConversation(courseId: 3, conversationId: 462)
        XCTAssertFalse(navigation.isShowing(.conversation(id: 462)))
    }

    func testShownConversationIsVisibleUntilItsViewIsRemoved() async throws {
        let navigation = NavigationController()
        let (controller, _) = try host(
            Text(verbatim: "Conversation")
                .reportsVisibleCommunication(.conversation(id: 462))
                .environment(navigation)
                .environment(\.scenePhase, .active)
        )
        try await waitUntil("the shown conversation is visible") { navigation.isShowing(.conversation(id: 462)) }
        controller.rootView = AnyView(Text(verbatim: "Other").environment(navigation))
        try await waitUntil("the removed conversation is no longer visible") { !navigation.isShowing(.conversation(id: 462)) }
    }

    func testConversationInInactiveSceneIsNotVisible() async throws {
        let navigation = NavigationController()
        _ = try host(
            VStack {
                Text(verbatim: "Inactive")
                    .reportsVisibleCommunication(.conversation(id: 462))
                    .environment(\.scenePhase, .inactive)
                Text(verbatim: "Active")
                    .reportsVisibleCommunication(.conversation(id: 275))
                    .environment(\.scenePhase, .active)
            }
            .environment(navigation)
        )
        // Both reporters start in the same update, so once the active one counts the inactive one has decided too.
        try await waitUntil("the active conversation is visible") { navigation.isShowing(.conversation(id: 275)) }
        XCTAssertFalse(navigation.isShowing(.conversation(id: 462)))
    }

    func testConversationFollowsTheScenePhase() async throws {
        let navigation = NavigationController()
        let scene = SceneState()
        _ = try host(ConversationInScene(scene: scene).environment(navigation))
        try await waitUntil("the conversation of the active scene is visible") { navigation.isShowing(.conversation(id: 462)) }

        scene.phase = .inactive
        try await waitUntil("the conversation of the inactive scene is no longer visible") {
            !navigation.isShowing(.conversation(id: 462))
        }

        scene.phase = .active
        try await waitUntil("the conversation is visible again once the scene is active") {
            navigation.isShowing(.conversation(id: 462))
        }
    }

    func testConversationCoveredByLectureMediaIsNotVisible() async throws {
        let navigation = NavigationController()
        navigation.selectedCourse = CoursePath(id: 3)
        _ = try host(
            Text(verbatim: "Conversation")
                .reportsVisibleCommunication(.conversation(id: 462))
                .environment(navigation)
                .environment(\.scenePhase, .active)
        )
        try await waitUntil("the conversation is visible") { navigation.isShowing(.conversation(id: 462)) }

        navigation.openLectureMedia(courseId: 3, lectureId: 1)
        XCTAssertFalse(navigation.isShowing(.conversation(id: 462)), "Lecture media opened from a message covers the conversation")

        navigation.lectureMediaPath.removeLast()
        XCTAssertTrue(navigation.isShowing(.conversation(id: 462)), "Closing the lecture media shows the conversation again")
    }

    func testConversationCoveredByItsThreadIsNoLongerVisible() async throws {
        let navigation = NavigationController()
        let stack = Stack()
        _ = try host(ConversationWithThreads(stack: stack).environment(navigation).environment(\.scenePhase, .active))
        try await waitUntil("the conversation is visible") { navigation.isShowing(.conversation(id: 462)) }

        stack.path = [51]
        try await waitUntil("the thread is visible and covers the conversation") {
            navigation.isShowing(.thread(conversationId: 462, postId: 51)) && !navigation.isShowing(.conversation(id: 462))
        }

        stack.path = []
        try await waitUntil("the conversation is visible again after Back") {
            navigation.isShowing(.conversation(id: 462)) && !navigation.isShowing(.thread(conversationId: 462, postId: 51))
        }
    }
}
