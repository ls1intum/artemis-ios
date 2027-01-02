import Foundation
import SharedModels
import UserStore

extension ConversationViewModel {
    /// Tells the server that the user saw a new message of someone else, because it arrived while they read this
    /// conversation, wherever it is open. Without it, the server counts the message as unread, and the list shows it
    /// when the user returns to it.
    ///
    /// A message that arrives unseen replaces a read that has not been sent yet.
    func readIfReading(_ messageWebsocketDTO: MessageWebsocketDTO) {
        let post = messageWebsocketDTO.post
        guard readsVisibleMessages,
              messageWebsocketDTO.action == .create,
              post.conversation?.id == conversation.id,
              !(conversation.baseConversation.isMuted ?? false) else {
            return
        }
        if let ownId = currentUserId(), post.author?.id == ownId {
            return
        }
        readTask?.cancel()
        readTask = nil
        guard isReading(conversation.id) else {
            return
        }
        markAsRead()
    }

    /// Tells the server that the user saw the messages of this conversation. If that fails, they stay unread.
    func markAsRead() {
        guard readsVisibleMessages else {
            return
        }
        readTask?.cancel()
        let service = messagesService
        let courseId = course.id
        let conversationId = conversation.id
        let sessionID = sessionID
        // Sent only with the credentials of the session the conversation was opened in, and without keeping the model.
        readTask = Task {
            guard !Task.isCancelled else {
                return
            }
            _ = await UserSession.withRequiredSession(sessionID) {
                await service.markConversationAsRead(for: courseId, and: conversationId)
            }
        }
    }
}
