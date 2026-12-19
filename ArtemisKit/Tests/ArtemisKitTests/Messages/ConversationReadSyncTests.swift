import APIClient
import Common
import Foundation
import SharedModels
import UserNotifications
import XCTest
@testable import Messages

/// A conversation read on another device, or with "mark all as read", stayed unread in the list and kept its
/// notifications on this one until the next reload. The server now names the read conversations on a user topic.
@MainActor
final class ConversationReadSyncTests: XCTestCase {

    private typealias Notifications = NotificationMuteActionTests.Notifications

    private func channel(id: Int64, unread: Int) -> Conversation {
        var channel = Channel.mock
        channel.id = id
        channel.unreadMessagesCount = unread
        return .channel(conversation: channel)
    }

    private func notification(_ identifier: String, conversationId: Int64) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        let info = """
            {"author":"A","channel":"C","course":"K","userId":1,"courseId":3,"channelId":\(conversationId),"messageId":40,\
            "messageContent":"text","isReply":false}
            """
        // The core modules keep this userInfo key internal; "communicationInfo" is the key they store the info under.
        content.userInfo = ["communicationInfo": Data(info.utf8)]
        return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }

    private func makeModel(notifications: Notifications) -> MessagesAvailableViewModel {
        let model = MessagesAvailableViewModel(course: MessagesServiceStub.course,
                                               messagesService: MessagesServiceStub(),
                                               notifications: notifications)
        model.allConversations = .done(response: [channel(id: 1, unread: 3), channel(id: 2, unread: 5), channel(id: 3, unread: 2)])
        return model
    }

    private func unreadCounts(of model: MessagesAvailableViewModel) -> [Int?] {
        model.allConversations.value?.map { $0.baseConversation.unreadMessagesCount } ?? []
    }

    func testThePayloadOfTheServerDecodes() {
        let read = JSONDecoder.getTypeFromSocketMessage(type: ConversationReadDTO.self, message: #"{"conversationIds":[1,2]}"#)

        XCTAssertEqual(read?.conversationIds, [1, 2])
    }

    func testOnlyTheReadConversationsShowNothingUnread() async {
        let model = makeModel(notifications: Notifications(delivered: []))

        await model.onConversationsRead(ConversationReadDTO(conversationIds: [1, 3]))

        XCTAssertEqual(unreadCounts(of: model), [0, 5, 0])
    }

    func testExactlyTheNotificationsOfTheReadConversationsAreRemoved() async {
        let notifications = Notifications(delivered: [
            notification("a", conversationId: 1),
            notification("b", conversationId: 2),
            notification("c", conversationId: 3),
            notification("d", conversationId: 1)
        ])
        let model = makeModel(notifications: notifications)

        await model.onConversationsRead(ConversationReadDTO(conversationIds: [1, 3]))

        XCTAssertEqual(notifications.removed.sorted(), ["a", "c", "d"])
        XCTAssertEqual(notifications.delivered.map(\.identifier), ["b"])
        // The badge counts the notification that remains.
        XCTAssertEqual(notifications.badges, [1])
    }

    /// A read of this device that failed and reloads the count must not overwrite the read from the server.
    func testARunningReadLapses() async {
        let model = makeModel(notifications: Notifications(delivered: []))
        let request = model.nextReadRequest(for: 1)

        await model.onConversationsRead(ConversationReadDTO(conversationIds: [1]))

        XCTAssertNotEqual(model.readRequests[1], request)
    }

    func testUnknownConversationsChangeNoCount() async {
        let model = makeModel(notifications: Notifications(delivered: []))

        await model.onConversationsRead(ConversationReadDTO(conversationIds: [99]))

        XCTAssertEqual(unreadCounts(of: model), [3, 5, 2])
    }

    /// The read state comes from the server, so the notifications go even while the list is still loading.
    func testNotificationsAreRemovedBeforeTheListLoaded() async {
        let notifications = Notifications(delivered: [notification("a", conversationId: 1)])
        let model = makeModel(notifications: notifications)
        model.allConversations = .loading

        await model.onConversationsRead(ConversationReadDTO(conversationIds: [1]))

        XCTAssertEqual(notifications.removed, ["a"])
        XCTAssertNil(model.allConversations.value)
    }
}
