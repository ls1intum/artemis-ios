import Navigation
import SharedModels
import SwiftUI
import XCTest
@testable import Messages

/// A message whose content cannot wrap to the width of the screen must not widen the conversation. The other messages
/// and the composer would be outside of the screen then.
@MainActor
final class MessageLayoutWidthTests: XCTestCase {
    private static let screen = CGRect(x: 0, y: 0, width: 402, height: 874)

    func testTableWithManyColumnsKeepsTheComposerOnScreen() async throws {
        let row = "|" + String(repeating: " a |", count: 30)
        let separator = "|" + String(repeating: "---|", count: 30)

        try await assertConversationFitsTheScreen(content: [row, separator, row].joined(separator: "\n"))
    }

    func testDeeplyNestedListKeepsTheComposerOnScreen() async throws {
        let items = (0..<20).map { String(repeating: "  ", count: $0) + "- a" }

        try await assertConversationFitsTheScreen(content: items.joined(separator: "\n"))
    }

    private func assertConversationFitsTheScreen(content: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        var message = Message(id: 9001)
        message.author = MessagesServiceStub.alice
        message.creationDate = Date(timeIntervalSince1970: 1_760_000_000)
        message.content = content
        let viewModel = try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            skipLoadingData: true)
        viewModel.messages = [.message(message)]
        let controller = UIHostingController(rootView: NavigationStack { ConversationView(viewModel: viewModel) }
            .environment(NavigationController()))
        let window = try makeTestWindow(frame: Self.screen, file: file, line: line)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        window.layoutIfNeeded()

        let composer = try XCTUnwrap(first(MessageComposerTextView.self, in: controller.view), file: file, line: line)
        let messages = try XCTUnwrap(first(UIScrollView.self, in: controller.view), file: file, line: line)
        let composerFrame = composer.convert(composer.bounds, to: window)
        XCTAssertGreaterThanOrEqual(composerFrame.minX, 0, "composer", file: file, line: line)
        XCTAssertLessThanOrEqual(composerFrame.maxX, Self.screen.width, "composer", file: file, line: line)
        XCTAssertEqual(messages.convert(messages.bounds, to: window).width, Self.screen.width, "messages", file: file, line: line)
        // An iPhone Duo keeps the content away from one side.
        let insets = window.safeAreaInsets
        XCTAssertEqual(messages.contentSize.width, Self.screen.width - insets.left - insets.right, "content of the messages",
                       file: file, line: line)
    }

    private func first<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let match = view as? T {
            return match
        }
        return view.subviews.lazy.compactMap { self.first(type, in: $0) }.first
    }
}
