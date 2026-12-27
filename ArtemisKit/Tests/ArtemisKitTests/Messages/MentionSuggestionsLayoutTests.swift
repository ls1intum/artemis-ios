import Common
import SharedModels
import SharedServices
import SwiftUI
import XCTest
@testable import Messages

/// The suggestions for a mention are listed below each other, so that each of them can be read and chosen.
@MainActor
final class MentionSuggestionsLayoutTests: XCTestCase {
    private static let count = 10

    func testMembersAreListedBelowEachOther() async throws {
        let model = try makeComposer()
        let suggestions = model.makeMemberMentionViewModel()
        suggestions.members = .done(response: (0..<Self.count).map { index in
            var member = UserNameAndLoginDTO()
            member.name = "Lorem \(index)"
            member.login = "lorem\(index)"
            return member
        })

        try assertRowsDoNotOverlap(SendMessageMentionMemberView(viewModel: suggestions, sendMessageViewModel: model))
    }

    func testChannelsAreListedBelowEachOther() async throws {
        let model = try makeComposer()
        let suggestions = model.makeChannelMentionViewModel()
        suggestions.channels = .done(response: (0..<Self.count).map { ChannelIdAndNameDTO(id: $0, name: "lorem-\($0)") })

        try assertRowsDoNotOverlap(SendMessageMentionChannelView(viewModel: suggestions, sendMessageViewModel: model))
    }

    private func makeComposer() throws -> SendMessageViewModel {
        SendMessageViewModel(course: MessagesServiceStub.course, conversation: MessagesServiceStub.conversation, configuration: .message,
                             delegate: SendMessageViewModelDelegate(presentError: { _ in }, sendMessage: { _ in }),
                             messagesRepository: try MessagesRepository(inMemory: true), messagesService: MessagesServiceStub(),
                             courseService: CourseServiceFactory.testValue)
    }

    private func assertRowsDoNotOverlap(_ view: some View, file: StaticString = #filePath, line: UInt = #line) throws {
        // The composer is a bar below the messages, which changes how a scroll view inside of it lays out its content.
        let controller = UIHostingController(rootView: Color.clear.safeAreaBar(edge: .bottom) { view.frame(height: 144) })
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844), file: file, line: line)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        window.layoutIfNeeded()

        let scrollView = try XCTUnwrap(firstScrollView(in: controller.view), file: file, line: line)
        let textHeight = UIFont.preferredFont(forTextStyle: .body).lineHeight
        XCTAssertGreaterThanOrEqual(scrollView.contentSize.height, CGFloat(Self.count) * textHeight, file: file, line: line)
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { self.firstScrollView(in: $0) }.first
    }
}
