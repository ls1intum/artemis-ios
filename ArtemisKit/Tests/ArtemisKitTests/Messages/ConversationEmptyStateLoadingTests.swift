import Navigation
import SwiftUI
import XCTest
@testable import Messages

/// A conversation only says that it has no messages once it knows.
@MainActor
final class ConversationEmptyStateLoadingTests: XCTestCase {
    func testNoMessagesIsNotShownWhileLoading() async throws {
        let model = ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: try MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            loginSession: LoginSessionStub(),
            queuedMessageService: QueuedMessageServiceSpy(),
            skipLoadingData: true)
        model.isLoadingMessages = true
        let navigationController = NavigationController()
        navigationController.courseTab = .communication
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 760))
        window.rootViewController = UIHostingController(rootView: ConversationView(viewModel: model).environment(navigationController))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        window.layoutIfNeeded()
        XCTAssertLessThan(try contentHeight(in: window), 50, "The empty state is shown while the messages are loading")

        model.isLoadingMessages = false

        let deadline = ContinuousClock.now + .seconds(10)
        while try contentHeight(in: window) < 50, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertGreaterThan(try contentHeight(in: window), 50, "The empty state is missing")
    }

    private func contentHeight(in window: UIWindow) throws -> CGFloat {
        var pending: [UIView] = [window]
        var heights = [CGFloat]()
        while let view = pending.popLast() {
            if let scrollView = view as? UIScrollView, !(view is UITextView) {
                heights.append(scrollView.contentSize.height)
            }
            pending += view.subviews
        }
        return try XCTUnwrap(heights.max())
    }
}
