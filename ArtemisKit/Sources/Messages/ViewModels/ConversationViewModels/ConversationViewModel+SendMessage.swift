import Common
import Foundation
import SharedModels
import SwiftyBeaver
import UserStore

extension ConversationViewModel {
    /// Removes a queued message that was sent, unless its session ended, whose end removed the queue already.
    func removeSentOfflineMessage(_ message: ConversationOfflineMessageModel) {
        loginSession.performIfCurrent(sessionID) {
            if let index = offlineMessages.firstIndex(of: message) {
                messagesRepository.delete(conversationOfflineMessage: offlineMessages.remove(at: index))
            }
        }
    }
}

fileprivate extension ConversationViewModel {

    // MARK: Send message

    func sendMessage(text: String) async -> Bool {
        if let host = userSession.institution?.baseURL?.host() {
            do {
                // A message is only queued while the session of the conversation lasts, so the next account never sends it.
                guard let offlineMessage = try loginSession.performIfCurrent(sessionID, {
                    try messagesRepository.insertConversationOfflineMessage(
                        host: host, courseId: course.id, conversationId: Int(conversation.id), date: .now, text: text
                    )
                }) else {
                    return false
                }
                offlineMessages.append(offlineMessage)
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
        self.init(presentError: conversationViewModel.presentError, sendMessageWithResult: conversationViewModel.sendMessage)
    }
}
