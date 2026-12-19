import Navigation
import PushNotifications
import XCTest
@testable import Messages

/// A notification about a message that is already on screen must not show a banner. Banners appeared even while the
/// conversation or the thread of the message was open.
@MainActor
final class NotificationPresentationTests: XCTestCase {

    private let shown: UNNotificationPresentationOptions = [.banner, .badge, .sound]

    private func userInfo(channelId: Int = 462,
                          messageId: Int,
                          postId: Int?,
                          isReply: Bool,
                          target: String? = nil) throws -> [AnyHashable: Any] {
        let postIdJSON = postId.map { #""postId":\#($0),"# } ?? ""
        let json = """
        {"author":"A","channel":"C","course":"K","userId":1,"courseId":3,"channelId":\(channelId),"messageId":\(messageId),\(postIdJSON)\
        "messageContent":"text","isReply":\(isReply)}
        """
        let info = try PushNotificationCommunicationInfo(with: Data(json.utf8))
        // The core modules keep these userInfo keys internal; these are the values they store the data under.
        var userInfo: [AnyHashable: Any] = ["communicationInfo": info.asData]
        userInfo["target"] = target
        return userInfo
    }

    private func options(_ userInfo: [AnyHashable: Any], visible: [VisibleCommunication]) -> UNNotificationPresentationOptions {
        NotificationPresentation.options(for: userInfo, isShowing: visible.contains)
    }

    func testPostInVisibleConversationIsHidden() throws {
        let post = try userInfo(messageId: 51, postId: 51, isReply: false)
        XCTAssertEqual(options(post, visible: [.conversation(id: 462)]), [])
    }

    func testPostInOtherConversationIsShown() throws {
        let post = try userInfo(channelId: 275, messageId: 51, postId: 51, isReply: false)
        XCTAssertEqual(options(post, visible: [.conversation(id: 462)]), shown)
    }

    func testPostIsShownWhenNothingIsVisible() throws {
        let post = try userInfo(messageId: 51, postId: 51, isReply: false)
        XCTAssertEqual(options(post, visible: []), shown)
    }

    func testAnswerIsShownWhileOnlyItsConversationIsVisible() throws {
        let answer = try userInfo(messageId: 17, postId: 51, isReply: true)
        XCTAssertEqual(options(answer, visible: [.conversation(id: 462)]), shown)
    }

    func testAnswerInVisibleThreadIsHidden() throws {
        let answer = try userInfo(messageId: 17, postId: 51, isReply: true)
        XCTAssertEqual(options(answer, visible: [.thread(conversationId: 462, postId: 51)]), [])
    }

    func testAnswerInOtherThreadIsShown() throws {
        let answer = try userInfo(messageId: 17, postId: 52, isReply: true)
        XCTAssertEqual(options(answer, visible: [.thread(conversationId: 462, postId: 51)]), shown)
    }

    func testPostIsShownWhileOnlyAThreadOfItsConversationIsVisible() throws {
        let post = try userInfo(messageId: 53, postId: 53, isReply: false)
        XCTAssertEqual(options(post, visible: [.thread(conversationId: 462, postId: 51)]), shown)
    }

    func testOlderAnswerWithoutRootPostUsesTheTargetsFocusPost() throws {
        let answer = try userInfo(messageId: 17, postId: nil, isReply: true,
                                  target: "courses/3/communication?conversationId=462&focusPostId=51")
        XCTAssertEqual(options(answer, visible: [.thread(conversationId: 462, postId: 51)]), [])
    }

    func testNonCommunicationNotificationIsShown() {
        XCTAssertEqual(NotificationPresentation.options(for: ["target": "courses/3/exercises/1"], isShowing: { _ in true }), shown)
    }
}
