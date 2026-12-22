import Common
import Foundation
import SharedModels
import SwiftyBeaver
import UserStore

extension ConversationViewModel {
    /// Sends a queued message once more that failed finally, because the user asked for it.
    func retryQueuedMessage(clientID: UUID) async {
        await queuedMessageService.retry(clientID: clientID)
    }

    /// Queues a reply to `post`, which the queued message service then sends, also in the background.
    func queueAnswer(text: String, to post: Message) async -> Bool {
        guard let host = userSession.institution?.baseURL?.host() else {
            log.verbose("Host is nil")
            return false
        }
        do {
            let requestData = try QueuedMessageRequestBody.reply(courseId: course.id, post: post, text: text)
            // A reply is only queued while the session of the conversation lasts, so the next account never sends it.
            guard try loginSession.performIfCurrent(sessionID, {
                try messagesRepository.insertMessageOfflineAnswer(host: host, courseId: course.id, conversationId: Int(conversation.id),
                                                                  messageId: Int(post.id), date: .now, text: text, requestData: requestData)
            }) != nil else {
                return false
            }
            fetchOfflineAnswers(of: post.id)
            await queuedMessageService.dispatch()
            return true
        } catch {
            presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            return false
        }
    }
}

fileprivate extension ConversationViewModel {

    // MARK: Send message

    func sendMessage(text: String) async -> Bool {
        if let host = userSession.institution?.baseURL?.host() {
            do {
                let requestData = try QueuedMessageRequestBody.message(courseId: course.id, conversation: conversation, text: text)
                // A message is only queued while the session of the conversation lasts, so the next account never sends it.
                guard let offlineMessage = try loginSession.performIfCurrent(sessionID, {
                    try messagesRepository.insertConversationOfflineMessage(
                        host: host, courseId: course.id, conversationId: Int(conversation.id), date: .now, text: text, requestData: requestData
                    )
                }) else {
                    return false
                }
                offlineMessages.append(offlineMessage)
                await queuedMessageService.dispatch()
                return true
            } catch {
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            }
        } else {
            log.verbose("Host is nil")
        }
        return false
    }
}

// MARK: - ConversationViewModel+SendMessageViewModelDelegate

extension SendMessageViewModelDelegate {
    init(_ conversationViewModel: ConversationViewModel) {
        self.init(presentError: conversationViewModel.presentError,
                  sendMessageWithResult: conversationViewModel.sendMessage,
                  queueAnswer: conversationViewModel.queueAnswer)
    }
}
