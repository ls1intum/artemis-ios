//
//  SchemaV2.swift
//  ArtemisKit
//

import Foundation
import SwiftData

/// Adds what sending a queued message or reply without an open screen needs: a stable id, the request it was queued
/// for, its failed attempts and the upload that may be sending it.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            Server.self,
            Course.self,
            Conversation.self,
            ConversationOfflineMessage.self,
            Message.self,
            MessageOfflineAnswer.self
        ]
    }

    @Model
    final class Server {
        @Attribute(.unique)
        var host: String

        var lastAccessDate: Date

        @Relationship(deleteRule: .cascade)
        var courses: [Course]

        init(host: String, lastAccessDate: Date, courses: [Course] = []) {
            self.host = host
            self.lastAccessDate = lastAccessDate
            self.courses = courses
        }
    }

    @Model
    final class Course {
        var server: Server?

        @Attribute(.unique)
        var courseId: Int

        @Relationship(deleteRule: .cascade)
        var conversations: [Conversation]

        init(server: Server, courseId: Int, conversations: [Conversation] = []) {
            self.server = server
            self.courseId = courseId
            self.conversations = conversations
        }
    }

    // MARK: Conversation

    @Model
    final class Conversation {
        var course: Course?

        @Attribute(.unique)
        var conversationId: Int

        @Relationship(deleteRule: .cascade, inverse: \ConversationOfflineMessage.conversation)
        var offlineMessages: [ConversationOfflineMessage]

        /// A user's draft of a message, which they began to compose.
        var messageDraft: String

        init(
            course: Course,
            conversationId: Int,
            offlineMessages: [ConversationOfflineMessage] = [],
            messageDraft: String = ""
        ) {
            self.course = course
            self.conversationId = conversationId
            self.offlineMessages = offlineMessages
            self.messageDraft = messageDraft
        }
    }

    @Model
    final class ConversationOfflineMessage {
        var conversation: Conversation

        var date: Date
        var text: String

        /// Identifies the message across launches, in uploads and in its failure notification.
        var clientID: UUID?
        /// The encoded conversation that the request needs, captured when the message was queued.
        var requestData: Data?
        /// Failed attempts that count towards the limit.
        var failedAttempts: Int = 0
        var lastFailureDate: Date?
        /// The message is sent again only when the user asks for it.
        var hasFailedFinally: Bool = false
        /// The upload that may be sending the message, saved before it starts.
        var uploadAttemptID: UUID?

        init(conversation: Conversation, date: Date, text: String, requestData: Data? = nil) {
            self.conversation = conversation
            self.date = date
            self.text = text
            self.clientID = UUID()
            self.requestData = requestData
        }
    }

    // MARK: Message

    @Model
    final class Message {
        var conversation: Conversation?

        @Attribute(.unique)
        var messageId: Int

        @Relationship(deleteRule: .cascade, inverse: \MessageOfflineAnswer.message)
        var offlineAnswers: [MessageOfflineAnswer]

        /// A user's draft of an answer message, which they began to compose.
        var answerMessageDraft: String

        init(
            conversation: Conversation?,
            messageId: Int,
            offlineAnswers: [MessageOfflineAnswer] = [],
            answerMessageDraft: String = ""
        ) {
            self.conversation = conversation
            self.messageId = messageId
            self.offlineAnswers = offlineAnswers
            self.answerMessageDraft = answerMessageDraft
        }
    }

    @Model
    final class MessageOfflineAnswer {
        var message: Message

        var date: Date
        var text: String

        /// Identifies the message across launches, in uploads and in its failure notification.
        var clientID: UUID?
        /// The encoded message that is answered that the request needs, captured when the message was queued.
        var requestData: Data?
        /// Failed attempts that count towards the limit.
        var failedAttempts: Int = 0
        var lastFailureDate: Date?
        /// The message is sent again only when the user asks for it.
        var hasFailedFinally: Bool = false
        /// The upload that may be sending the message, saved before it starts.
        var uploadAttemptID: UUID?

        init(message: Message, date: Date, text: String = "", requestData: Data? = nil) {
            self.message = message
            self.date = date
            self.text = text
            self.clientID = UUID()
            self.requestData = requestData
        }
    }
}
