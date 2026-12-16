//
//  ConversationListOrder.swift
//  ArtemisKit
//

import Foundation
import SharedModels

/// Decides which conversations of the list have unread messages and in which order the list shows them.
/// It follows the sidebar of the Artemis web client: unread direct and group chats form a section of their own at the top,
/// and every other section lists its unread conversations first.
enum ConversationListOrder {

    /// Muted conversations never count as unread. The server does not count their messages either.
    static func hasUnreadMessages(_ conversation: any BaseConversation) -> Bool {
        (conversation.unreadMessagesCount ?? 0) > 0 && !isMuted(conversation)
    }

    /// The direct and group chats with unread messages, which the list shows in a section above all others.
    /// Favorites come first, then direct chats before group chats, and within these the most recent message first.
    static func unreadChats(in conversations: [any BaseConversation]) -> [any BaseConversation] {
        conversations
            .filter { ($0.type == .oneToOneChat || $0.type == .groupChat) && hasUnreadMessages($0) }
            .sorted { lhs, rhs in
                if isFavorite(lhs) != isFavorite(rhs) {
                    return isFavorite(lhs)
                }
                if lhs.type != rhs.type {
                    return lhs.type == .oneToOneChat
                }
                return (lhs.lastMessageDate ?? .distantPast) > (rhs.lastMessageDate ?? .distantPast)
            }
    }

    /// Conversations with unread messages first and muted ones last. Within these groups the order stays as it is, so that filtering the result by type keeps this order.
    static func unreadFirst(_ conversations: [any BaseConversation]) -> [any BaseConversation] {
        let unread = conversations.filter { hasUnreadMessages($0) }
        let muted = conversations.filter { isMuted($0) }
        let others = conversations.filter { !hasUnreadMessages($0) && !isMuted($0) }
        return unread + others + muted
    }

    private static func isMuted(_ conversation: any BaseConversation) -> Bool {
        conversation.isMuted ?? false
    }

    private static func isFavorite(_ conversation: any BaseConversation) -> Bool {
        conversation.isFavorite ?? false
    }
}
