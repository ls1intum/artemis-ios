import PushNotifications
import XCTest
@testable import Messages

/// A reply from a notification must go to the root post of its thread. For answers the notified message is the answer
/// itself, so using its id sent the reply to a post that does not exist or to the wrong thread.
@MainActor
final class NotificationReplyTargetTests: XCTestCase {

    private func info(messageId: Int, postId: Int?, isReply: Bool) throws -> PushNotificationCommunicationInfo {
        let postIdJSON = postId.map { #""postId":\#($0),"# } ?? ""
        let json = """
        {"author":"A","channel":"C","course":"K","userId":1,"courseId":3,"channelId":275,"messageId":\(messageId),\(postIdJSON)\
        "messageContent":"text","isReply":\(isReply)}
        """
        return try PushNotificationCommunicationInfo(with: Data(json.utf8))
    }

    func testDraftKeyUsesTheRootPostForAnswers() throws {
        let answer = try info(messageId: 900, postId: 40, isReply: true)
        let key = NotificationMessageResponseHandler.draftKey(host: "artemis.example", info: answer, parentPostId: 40)
        XCTAssertEqual(key, MessagesRepository.DraftKey(host: "artemis.example", courseId: 3, conversationId: 275, messageId: 40))
    }

    func testReplyIsPossibleWhenTheNotificationNamesTheRootPost() throws {
        let answer = try info(messageId: 900, postId: 40, isReply: true)
        XCTAssertNotNil(NotificationAction.reply(responseText: "hi", info: answer, userInfo: [:], sessionID: nil))
    }

    func testReplyToATopLevelMessageNeedsNoRootPostId() throws {
        let post = try info(messageId: 40, postId: nil, isReply: false)
        XCTAssertNotNil(NotificationAction.reply(responseText: "hi", info: post, userInfo: [:], sessionID: nil))
    }

    func testAnswerFromAnOlderNotificationUsesTheTargetsFocusPost() throws {
        let answer = try info(messageId: 900, postId: nil, isReply: true)
        // The core modules keep this userInfo key internal; "target" is the value they store the relative path under.
        let userInfo: [AnyHashable: Any] = ["target": "/courses/3/communication?conversationId=275&focusPostId=40"]
        XCTAssertNotNil(NotificationAction.reply(responseText: "hi", info: answer, userInfo: userInfo, sessionID: nil))
    }

    func testAnswerWithoutAnyRootPostIsNotSentToAGuessedPost() throws {
        let answer = try info(messageId: 900, postId: nil, isReply: true)
        XCTAssertNil(NotificationAction.reply(responseText: "hi", info: answer, userInfo: [:], sessionID: nil))
    }
}
