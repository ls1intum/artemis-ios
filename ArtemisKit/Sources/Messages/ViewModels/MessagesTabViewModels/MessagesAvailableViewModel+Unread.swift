//
//  MessagesAvailableViewModel+Unread.swift
//  ArtemisKit
//

import APIClient
import Common
import Foundation
import SharedModels
import UserStore

extension MessagesAvailableViewModel {
    /// Whether the conversation can be marked as unread: it has a message and nothing unread, and it is neither archived nor
    /// muted. Muted conversations never count as unread, so marking one would show nothing.
    func canMarkAsUnread(_ conversation: BaseConversation) -> Bool {
        conversation.lastMessageDate != nil
            && (conversation.unreadMessagesCount ?? 0) == 0
            && !(conversation.isHidden ?? false)
            && !(conversation.isMuted ?? false)
    }

    /// Marks the newest message of someone else in the conversation as unread, because the server marks messages and
    /// never a conversation as unread, and rejects the messages of the user. Shows what the server says afterwards, so that
    /// the unread counts never differ from it. Does nothing while another request runs, so that a double tap sends one request.
    func markConversationAsUnread(conversationId: Int64) async {
        guard !isLoading else {
            return
        }
        isLoading = true
        defer { isLoading = false }
        let messages = await messagesService.getMessages(for: courseId, and: conversationId, filter: MessageRequestFilter(), page: 0)
        switch messages {
        case .loading:
            return
        case .failure(let error):
            presentError(userFacingError: error)
        case .done(let messages):
            guard let message = newestMessageOfOthers(in: messages) else {
                presentError(userFacingError: UserFacingError(title: String(localized: .noMessageToMarkAsUnread)))
                return
            }
            // Only a member can have unread messages, and the first read of a course-wide channel makes the user one.
            _ = await messagesService.markConversationAsRead(for: courseId, and: conversationId)
            await markAsUnread(message, in: conversationId)
        }
    }

    private func newestMessageOfOthers(in messages: [Message]) -> Message? {
        let ownId = userSession.user?.id
        return messages
            .filter { $0.author?.id != ownId }
            .max { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
    }

    private func markAsUnread(_ message: Message, in conversationId: Int64) async {
        let result = await messagesService.markMessageAsUnread(for: courseId, conversationId: conversationId, messageId: message.id)
        switch result {
        case .notStarted, .loading:
            break
        case .success:
            await loadConversations()
        case .failure(let error):
            if let apiClientError = error as? APIClientError {
                presentError(userFacingError: UserFacingError(error: apiClientError))
            } else {
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            }
        }
    }
}
