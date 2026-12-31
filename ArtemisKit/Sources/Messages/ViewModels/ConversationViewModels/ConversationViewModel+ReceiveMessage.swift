//
//  ConversationViewModel+ReceiveMessage.swift
//  ArtemisKit
//

import Foundation
import SharedModels

extension ConversationViewModel {

    func onMessageReceived(messageWebsocketDTO: MessageWebsocketDTO, loadingForwardedMessages: Bool = true) {
        // Guard message corresponds to conversation
        guard messageWebsocketDTO.post.conversation?.id == conversation.id else {
            return
        }
        missedEventsDuringReconcile?.append(messageWebsocketDTO)
        switch messageWebsocketDTO.action {
        case .create:
            handle(new: messageWebsocketDTO.post, loadingForwardedMessages: loadingForwardedMessages)
        case .update:
            handle(update: messageWebsocketDTO.post)
        case .delete:
            handle(delete: messageWebsocketDTO.post)
        default:
            return
        }
    }

    func handle(new message: Message, loadingForwardedMessages: Bool = true) {
        // Only insert message if it matches current filter
        guard filter.messageMatchesSelectedFilter(message) else {
            return
        }
        shouldScrollToId = message.id.description
        let (inserted, _) = messages.insert(.message(message))
        if inserted {
            diff += 1
        }
        guard loadingForwardedMessages else {
            return
        }
        Task {
            await loadForwardedMessages()
        }
    }

    func handle(update message: Message) {
        shouldScrollToId = nil
        if messages.contains(.of(id: message.id)) {
            let oldMessage = messages.first { $0.id == message.id }
            let newMessage = message.keepingUserValues(of: oldMessage?.rawValue)

            // If message no longer matches filter, remove it
            if !filter.messageMatchesSelectedFilter(newMessage) {
                handle(delete: message)
                return
            }

            messages.update(with: .message(newMessage))
        }
    }

    func handle(delete message: Message) {
        shouldScrollToId = nil
        let equal = messages.remove(.message(message))
        if equal != nil {
            diff -= 1
        }
    }
}
