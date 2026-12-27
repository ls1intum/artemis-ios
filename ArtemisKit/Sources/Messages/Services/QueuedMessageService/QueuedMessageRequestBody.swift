//
//  QueuedMessageRequestBody.swift
//  ArtemisKit
//

import Foundation
import SharedModels

/// The bodies of the requests that create a queued message or reply, encoded like `APIClient` encodes them.
enum QueuedMessageRequestBody {
    static func message(courseId: Int, conversation: Conversation, text: String) throws -> Data {
        try JSONEncoder().encode(MessagesServiceImpl.SendMessageRequest(courseId: courseId,
                                                                        visibleForStudents: true,
                                                                        displayPriority: .noInformation,
                                                                        conversation: conversation,
                                                                        content: text,
                                                                        hasForwardedMessages: nil))
    }

    static func reply(courseId: Int, post: Message, text: String) throws -> Data {
        try JSONEncoder().encode(MessagesServiceImpl.SendAnswerMessageRequest(resolvesPost: false, content: text, post: post, courseId: courseId))
    }
}
