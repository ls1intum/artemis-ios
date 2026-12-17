//
//  QueuedMessage.swift
//  ArtemisKit
//

import Foundation

/// Where a queued message goes: a message into a conversation, or a reply into the thread of a post.
struct QueuedMessageRoute: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case message
        case reply(postId: Int)
    }

    let kind: Kind
    let courseId: Int
    let conversationId: Int

    /// The path of the request that creates the message on the server.
    var resourceName: String {
        switch kind {
        case .message:
            "api/communication/courses/\(courseId)/messages"
        case .reply:
            "api/communication/courses/\(courseId)/answer-messages"
        }
    }

    /// The deep link that opens the conversation, or the thread for a reply.
    var target: String {
        switch kind {
        case .message:
            "courses/\(courseId)/communication?conversationId=\(conversationId)"
        case let .reply(postId):
            "courses/\(courseId)/communication?conversationId=\(conversationId)&focusPostId=\(postId)"
        }
    }
}

/// A queued message or reply, as the sender sees it. Both stored models conform.
protocol QueuedMessage: AnyObject {
    var clientID: UUID? { get set }
    var date: Date { get }
    var text: String { get }
    /// The body of the request that creates the message, captured when it was queued.
    var requestData: Data? { get set }
    var failedAttempts: Int { get set }
    var lastFailureDate: Date? { get set }
    var hasFailedFinally: Bool { get set }
    var uploadAttemptID: UUID? { get set }
    /// `nil` once the data it belongs to was removed.
    var route: QueuedMessageRoute? { get }
}

extension ConversationOfflineMessageModel: QueuedMessage {
    var route: QueuedMessageRoute? {
        guard let courseId = conversation.course?.courseId else {
            return nil
        }
        return QueuedMessageRoute(kind: .message, courseId: courseId, conversationId: conversation.conversationId)
    }
}

extension MessageOfflineAnswerModel: QueuedMessage {
    var route: QueuedMessageRoute? {
        guard let conversation = message.conversation, let courseId = conversation.course?.courseId else {
            return nil
        }
        return QueuedMessageRoute(kind: .reply(postId: message.messageId), courseId: courseId, conversationId: conversation.conversationId)
    }
}
