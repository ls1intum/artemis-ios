import SharedModels
import SwiftUI
import XCTest
@testable import Messages
@testable import Navigation

/// A link to a thread, for example of a tapped notification, opens the thread above its conversation. SwiftUI drops a
/// thread that is pushed before the conversation is on screen, so the thread waits for it.
@MainActor
final class ThreadLinkTests: XCTestCase {
    private let link = MessageHandler(courseId: 3, conversationId: 462, threadId: 51, conversationName: "general")
    private var window: UIWindow?

    override func setUp() async throws {
        try await super.setUp()
        // The shown views load their data. Without this, the requests reach the production server.
        RecordingURLProtocol.reset()
        URLProtocol.registerClass(RecordingURLProtocol.self)
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        URLProtocol.unregisterClass(RecordingURLProtocol.self)
        RecordingURLProtocol.reset()
        try await super.tearDown()
    }

    func testTheThreadWaitsForItsConversation() {
        let navigation = NavigationController()

        link.handle(with: navigation)

        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 462)
        XCTAssertTrue(navigation.tabPath.isEmpty, "The conversation is not on screen yet")

        navigation.openPendingThread()
        navigation.openPendingThread()

        XCTAssertEqual(navigation.tabPath.count, 1, "The thread is opened once")
    }

    func testALaterNavigationReplacesAWaitingThread() {
        let navigations: [(NavigationController) -> Void] = [
            { $0.goToCourseConversation(courseId: 3, conversationId: 462) },
            { $0.goToExercise(courseId: 3, exerciseId: 9) },
            { $0.closeConversation() },
            { $0.popToRoot() },
            { $0.selectedPath = ConversationPath(id: 7, coursePath: CoursePath(id: 3)) }
        ]
        for (index, navigate) in navigations.enumerated() {
            let navigation = NavigationController()
            link.handle(with: navigation)

            navigate(navigation)
            navigation.openPendingThread()

            XCTAssertTrue(navigation.tabPath.isEmpty, "Navigation \(index)")
        }
    }

    func testOpensTheThreadFromTheConversationList() async throws {
        let navigation = try await showCommunication()

        link.handle(with: navigation)

        try await assertThreadStaysOpen(navigation)
    }

    func testOpensTheThreadFromAnotherConversation() async throws {
        let navigation = try await showCommunication()
        navigation.goToCourseConversation(courseId: 3, conversationId: 7)
        try await Task.sleep(for: .milliseconds(500))

        link.handle(with: navigation)

        try await assertThreadStaysOpen(navigation)
    }

    func testOpensTheThreadFromItsOpenConversation() async throws {
        let navigation = try await showCommunication()
        navigation.goToCourseConversation(courseId: 3, conversationId: 462)
        try await Task.sleep(for: .milliseconds(500))

        link.handle(with: navigation)

        try await assertThreadStaysOpen(navigation)
    }

    private func showCommunication() async throws -> NavigationController {
        let navigation = NavigationController()
        navigation.selectedCourse = CoursePath(id: 3)
        navigation.courseTab = .communication
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: MessagesAvailableView(course: MessagesServiceStub.course)
            .environment(navigation))
        window.makeKeyAndVisible()
        self.window = window
        try await Task.sleep(for: .milliseconds(500))
        return navigation
    }

    private func assertThreadStaysOpen(_ navigation: NavigationController, line: UInt = #line) async throws {
        for _ in 0..<100 where navigation.tabPath.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(navigation.tabPath.count, 1, "The thread was opened", line: line)
        // SwiftUI would drop it while the conversation appears.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(navigation.tabPath.count, 1, "The thread stays open", line: line)
        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 462, line: line)
    }
}
