//
//  MessagesRepository+QueuedMessages.swift
//  ArtemisKit
//

import Foundation
import SwiftData

extension MessagesRepository {

    /// The queued messages and replies of the session that owns the stored data, oldest first.
    func fetchQueuedMessages(host: String) throws -> [any QueuedMessage] {
        try purge(host: host)
        let messages: [any QueuedMessage] = try container.mainContext.fetch(FetchDescriptor<ConversationOfflineMessageModel>())
        let replies: [any QueuedMessage] = try container.mainContext.fetch(FetchDescriptor<MessageOfflineAnswerModel>())
        return (messages + replies)
            .filter { $0.route != nil && isOnServer($0, host: host) }
            .sorted { $0.date < $1.date }
    }

    func fetchQueuedMessage(clientID: UUID, host: String) throws -> (any QueuedMessage)? {
        try fetchQueuedMessages(host: host).first { $0.clientID == clientID }
    }

    func delete(queuedMessage: any QueuedMessage) {
        if let message = queuedMessage as? ConversationOfflineMessageModel {
            container.mainContext.delete(message)
        } else if let reply = queuedMessage as? MessageOfflineAnswerModel {
            container.mainContext.delete(reply)
        }
    }

    /// Saves a change of the queue, and drops it if the save fails, so nothing is scheduled for a state that is not stored.
    func saveQueueChange() throws {
        do {
            try container.mainContext.save()
        } catch {
            container.mainContext.rollback()
            throw error
        }
    }

    func hasQueuedMessages(host: String) throws -> Bool {
        let messages = #Predicate<ConversationOfflineMessageModel> { message in
            if let course = message.conversation.course {
                course.server?.host == host
            } else {
                false
            }
        }
        let replies = #Predicate<MessageOfflineAnswerModel> { answer in
            if let conversation = answer.message.conversation, let course = conversation.course {
                course.server?.host == host
            } else {
                false
            }
        }
        return try container.mainContext.fetchCount(FetchDescriptor(predicate: messages)) > 0
            || container.mainContext.fetchCount(FetchDescriptor(predicate: replies)) > 0
    }

    private func isOnServer(_ message: any QueuedMessage, host: String) -> Bool {
        if let message = message as? ConversationOfflineMessageModel {
            return message.conversation.course?.server?.host == host
        }
        if let reply = message as? MessageOfflineAnswerModel {
            return reply.message.conversation?.course?.server?.host == host
        }
        return false
    }
}
