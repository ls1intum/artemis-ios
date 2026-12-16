import Common
import Navigation
import SharedModels
import SwiftUI
import UIKit
import XCTest
@testable import Messages

/// The menu of the conversation list holds one item, marking all conversations as read. A menu whose only item cannot
/// be used is not shown at all.
@MainActor
final class ConversationListToolbarTests: XCTestCase {

    private func channel(id: Int64, unread: Int) -> Conversation {
        var channel = Channel.mock
        channel.id = id
        channel.unreadMessagesCount = unread
        return .channel(conversation: channel)
    }

    private func host(unread: [Int]) throws -> (UIWindow, UIViewController) {
        let conversations = unread.enumerated().map { channel(id: Int64($0.offset + 1), unread: $0.element) }
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: MessagesServiceStub())
        model.allConversations = .done(response: conversations)
        let list = ConversationListView(viewModel: model, conversations: conversations, selectedConversation: .constant(nil))
        let controller = UIHostingController(rootView: NavigationStack { list }.environment(NavigationController()))
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        return (window, controller)
    }

    /// The items that SwiftUI puts in the center group of the navigation item for the secondary action of the toolbar.
    /// SwiftUI fills the group after the first layout passes, so this waits for items until the time is up, which an
    /// empty toolbar always takes.
    private func menuItems(of controller: UIViewController) async throws -> [UIBarButtonItem] {
        var items: [UIBarButtonItem] = []
        for _ in 0..<50 where items.isEmpty {
            controller.view.layoutIfNeeded()
            items = navigationItem(in: controller.view)?.centerItemGroups.flatMap(\.barButtonItems) ?? []
            try await Task.sleep(for: .milliseconds(20))
        }
        return items
    }

    private func navigationItem(in view: UIView) -> UINavigationItem? {
        (view as? UINavigationBar)?.topItem ?? view.subviews.lazy.compactMap { self.navigationItem(in: $0) }.first
    }

    func testTheMenuIsShownWhileAConversationIsUnread() async throws {
        let (window, controller) = try host(unread: [0, 3])
        defer { window.isHidden = true }

        let items = try await menuItems(of: controller)

        XCTAssertEqual(items.count, 1)
    }

    func testTheMenuIsHiddenWhenEverythingIsRead() async throws {
        let (window, controller) = try host(unread: [0, 0])
        defer { window.isHidden = true }

        let items = try await menuItems(of: controller)

        XCTAssertEqual(items.count, 0)
    }
}
