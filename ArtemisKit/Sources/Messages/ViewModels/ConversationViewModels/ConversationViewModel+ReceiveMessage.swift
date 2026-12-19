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

            // We do not get `authorRole` via websockets, thus we need to manually keep it
            var newMessage = message
            newMessage.authorRole = newMessage.authorRole ?? oldMessage?.rawValue.authorRole
            // Same for answers
            newMessage.answers = newMessage.answers?.map { answer in
                var newAnswer = answer
                let oldAnswer = oldMessage?.rawValue.answers?.first { $0.id == answer.id }
                newAnswer.authorRole = newAnswer.authorRole ?? oldAnswer?.authorRole
                return newAnswer
            }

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
