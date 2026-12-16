//
//  ConversationListOrder.swift
//  ArtemisKit
//

import Foundation
import SharedModels

/// Decides which conversations of the list have unread messages and in which order the list shows them.
/// All unread conversations form a section of their own at the top, like the unread channels of Slack. The web client of
/// Artemis only does this for direct and group chats and sorts unread channels to the top of their section instead.
enum ConversationListOrder {

    /// Muted conversations never count as unread. The server does not count their messages either.
    static func hasUnreadMessages(_ conversation: any BaseConversation) -> Bool {
        (conversation.unreadMessagesCount ?? 0) > 0 && !isMuted(conversation)
    }

    /// The conversations with unread messages, which the list shows in a section above all others. Pass the conversations
    /// that are not archived. Favorites come first, then direct chats, group chats and channels, and within these the most
    /// recent message first. The id decides between conversations that are equal otherwise.
    static func unreadConversations(in conversations: [any BaseConversation]) -> [any BaseConversation] {
        conversations
            .filter { $0.type != .unknown && hasUnreadMessages($0) }
            .sorted { lhs, rhs in
                if isFavorite(lhs) != isFavorite(rhs) {
                    return isFavorite(lhs)
                }
                if lhs.type != rhs.type {
                    return rank(of: lhs.type) < rank(of: rhs.type)
                }
                let lhsDate = lhs.lastMessageDate ?? .distantPast
                let rhsDate = rhs.lastMessageDate ?? .distantPast
                return lhsDate == rhsDate ? lhs.id < rhs.id : lhsDate > rhsDate
            }
    }

    /// Muted conversations after all others. Within these groups the order stays as it is, so that filtering the result
    /// by type keeps this order.
    static func mutedLast(_ conversations: [any BaseConversation]) -> [any BaseConversation] {
        conversations.filter { !isMuted($0) } + conversations.filter { isMuted($0) }
    }

    private static func rank(of type: ConversationType) -> Int {
        switch type {
        case .oneToOneChat: 0
        case .groupChat: 1
        case .channel: 2
        case .unknown: 3
        }
    }

    private static func isMuted(_ conversation: any BaseConversation) -> Bool {
        conversation.isMuted ?? false
    }

    private static func isFavorite(_ conversation: any BaseConversation) -> Bool {
        conversation.isFavorite ?? false
    }
}
