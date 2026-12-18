import Common
import SharedModels
import UserStore

extension MessagesAvailableViewModel {
    func readConversation(id: Int64) async {
        await markAsRead(conversationId: id, request: nextReadRequest(for: id))
    }

    /// Tells the server that the user has read the conversation, as the web client does. Only the latest `request`
    /// counts: a later read or a message that arrived unseen replaces it. If the server cannot be reached, it keeps
    /// counting the messages, and the list shows its count.
    func markAsRead(conversationId: Int64, request: Int) async {
        guard readRequests[conversationId] == request else {
            return
        }
        let service = messagesService
        let courseId = courseId
        let result = await UserSession.withRequiredSession(sessionID) {
            await service.markConversationAsRead(for: courseId, and: conversationId)
        }
        guard readRequests[conversationId] == request else {
            return
        }
        if case .success = result {
            setUnreadMessagesCount(0, of: conversationId)
            return
        }
        // Only the count of this conversation, and only while no later read or message has changed it.
        let reloaded = await UserSession.withRequiredSession(sessionID) {
            await service.getConversations(for: courseId)
        }
        guard case .done(let conversations) = reloaded,
              readRequests[conversationId] == request,
              let count = conversations.first(where: { $0.id == conversationId })?.baseConversation.unreadMessagesCount else {
            return
        }
        setUnreadMessagesCount(count, of: conversationId)
    }

    @discardableResult
    func nextReadRequest(for conversationId: Int64) -> Int {
        let request = (readRequests[conversationId] ?? 0) + 1
        readRequests[conversationId] = request
        return request
    }

    /// Marks the conversations as read that came into view with messages the user had not seen, for example after
    /// returning to the app or in the list beside the conversation on the iPad.
    func readVisibleConversations() async {
        let unread = allConversations.value?.filter { conversation in
            (conversation.baseConversation.unreadMessagesCount ?? 0) > 0 && isReading(conversation.id)
        } ?? []
        for conversation in unread {
            await readConversation(id: conversation.id)
        }
    }

    func setUnreadMessagesCount(_ count: Int, of conversationId: Int64) {
        guard var conversations = allConversations.value,
              let index = conversations.firstIndex(where: { $0.id == conversationId }) else {
            return
        }
        var conversation = conversations[index].baseConversation
        conversation.unreadMessagesCount = count
        guard let updatedConversation = Conversation(conversation: conversation) else {
            return
        }
        conversations[index] = updatedConversation
        allConversations = .done(response: conversations)
    }
}
