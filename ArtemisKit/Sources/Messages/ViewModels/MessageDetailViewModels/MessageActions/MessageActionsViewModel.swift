//
//  MessageActionsViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 18.03.25.
//

import Common
import Extensions
import Foundation
import Navigation
import RswiftResources
import SharedModels
import SwiftUI

@MainActor
@Observable
class MessageActionsViewModel {
    @ObservationIgnored var conversationViewModel: ConversationViewModel
    @ObservationIgnored @Binding var message: DataState<BaseMessage>
    let service = MessagesServiceFactory.shared

    var showForwardSheet = false
    var selectedConversation: Conversation?
    /// Whether a target is chosen. Without one, sending would do nothing.
    var canForward: Bool {
        selectedConversation != nil
    }
    var allConversations: DataState<[Conversation]> = .loading

    var showDeleteAlert = false
    @MainActor var canDelete: Bool {
        guard let message = message.value else {
            return false
        }

        if message.isCurrentUserAuthor {
            return true
        }

        guard let channel = conversationViewModel.conversation.baseConversation as? Channel else {
            return false
        }
        if channel.hasChannelModerationRights ?? false {
            return true
        }

        return false
    }

    var showEditSheet = false
    var canEdit: Bool {
        guard let message = message.value else {
            return false
        }

        if message.isCurrentUserAuthor {
            return true
        }

        return false
    }

    var canPin: Bool {
        guard let message = message.value, message is Message else {
            return false
        }

        // Channel: Only Moderators can pin
        let isModerator = (conversationViewModel.conversation.baseConversation as? Channel)?.hasChannelModerationRights ?? false
        if conversationViewModel.conversation.baseConversation is Channel && !isModerator {
            return false
        }

        // Group Chat: Only Creator can pin
        let isCreator = conversationViewModel.conversation.baseConversation.isCreator ?? false
        if conversationViewModel.conversation.baseConversation is GroupChat && !isCreator {
            return false
        }

        return true
    }

    init(conversationViewModel: ConversationViewModel, message: Binding<DataState<BaseMessage>>) {
        self.conversationViewModel = conversationViewModel
        self._message = message
    }

    /// State retains action models across redraws; refresh the SwiftUI binding before opening a sheet.
    func updateMessageBinding(_ message: Binding<DataState<BaseMessage>>) {
        _message = message
    }

    /// Preserve replies, reactions and other updates received while the edit request was pending.
    static func mergeAcceptedEdit(_ updated: BaseMessage, into current: BaseMessage?) -> BaseMessage? {
        guard let current, current.id == updated.id else { return nil }
        if var message = current as? Message, updated is Message {
            message.content = updated.content
            return message
        }
        if var answer = current as? AnswerMessage, updated is AnswerMessage {
            answer.content = updated.content
            return answer
        }
        return nil
    }

    @MainActor
    func deleteMessage(navController: NavigationController) {
        conversationViewModel.isLoading = true
        Task(priority: .userInitiated) {
            let success: Bool
            let tempMessage = message.value
            if message.value is AnswerMessage {
                success = await conversationViewModel.deleteAnswerMessage(messageId: message.value?.id)
            } else {
                success = await conversationViewModel.deleteMessage(messageId: message.value?.id)
            }
            conversationViewModel.isLoading = false
            conversationViewModel.selectedMessageId = nil
            if success {
                // if we deleted a Message and are in the MessageDetailView we pop it
                if !navController.tabPath.isEmpty && tempMessage is Message {
                    navController.tabPath.removeLast()
                }
            }
        }
    }

    func togglePinned() {
        guard let message = message.value as? Message else { return }
        Task {
            let result = await conversationViewModel.togglePinned(for: message)
            let oldRole = message.authorRole
            if var newMessageResult = result.value as? Message {
                newMessageResult.authorRole = oldRole
                newMessageResult.answers = newMessageResult.answers?.map { answer in
                    var newAnswer = answer
                    let oldAnswer = message.answers?.first { $0.id == answer.id }
                    newAnswer.authorRole = newAnswer.authorRole ?? oldAnswer?.authorRole
                    return newAnswer
                }
                self.$message.wrappedValue = .done(response: newMessageResult)
                conversationViewModel.selectedMessageId = nil
            }
        }
    }

    func toggleBookmark() {
        conversationViewModel.isLoading = true
        defer {
            conversationViewModel.isLoading = false
        }
        guard let message = message.value else { return }
        let post = message as? Message
        let answerPost = message as? AnswerMessage
        let postType: PostType = post != nil ? .post : .answer

        Task {
            let result: NetworkResponse
            if message.isBookmarked {
                result = await service.deleteSavedPost(with: message.id, of: postType)
            } else {
                result = await service.addSavedPost(with: message.id, of: postType)
            }

            switch result {
            case .success:
                // Toggle isSaved of Post/Answer
                if var post {
                    post.isSaved?.toggle()
                    self.$message.wrappedValue = .done(response: post)
                }
                if var answerPost {
                    answerPost.isSaved?.toggle()
                    self.$message.wrappedValue = .done(response: answerPost)
                }
                conversationViewModel.selectedMessageId = nil
            case .failure(let error):
                conversationViewModel.presentError(userFacingError: .init(title: R.string.localizable.bookmarkUpdateFailed(error.localizedDescription)))
            default:
                break
            }
        }
    }

    func forwardMessage(content: String) async -> Bool {
        guard let source = message.value, let selectedConversation else {
            return false
        }

        let course = conversationViewModel.course.id
        let service = MessagesServiceFactory.shared
        let result = await service.sendMessage(for: course,
                                               conversation: selectedConversation,
                                               content: content,
                                               hasForwardedMessages: true)

        switch result {
        case .done(let response):
            let sourceType: PostType = source is Message ? .post : .answer
            let forwardResult = await service.forwardMessage(sourceId: source.id,
                                                             sourceType: sourceType,
                                                             destinationId: response.id)
            switch forwardResult {
            case .failure(let error):
                conversationViewModel.presentError(userFacingError: error)
                return false
            case .done:
                break
            default:
                return false
            }
        case .failure(let error):
            conversationViewModel.presentError(userFacingError: error)
            return false
        default:
            return false
        }
        showForwardSheet = false
        return true
    }

    /// Loads the conversations that a message can be forwarded to, which are those the user may post in.
    func loadConversations() async {
        let service = conversationViewModel.messagesService
        allConversations = await service.getConversations(for: conversationViewModel.course.id).map { conversations in
            conversations.filter(\.isAllowedToPost)
        }
    }

    /// Preselects the conversation of the message as the target, unless the user may not post in it.
    func preselectCurrentConversation() {
        let conversation = conversationViewModel.conversation
        selectedConversation = conversation.isAllowedToPost ? conversation : nil
    }
}

// MARK: BaseMessage+isBookmarked
extension BaseMessage {
    var isBookmarked: Bool {
        let post = self as? Message
        let answerPost = self as? AnswerMessage
        return (post?.isSaved ?? false) || (answerPost?.isSaved ?? false)
    }
}
