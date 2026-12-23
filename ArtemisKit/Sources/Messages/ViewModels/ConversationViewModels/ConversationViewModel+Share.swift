import Navigation
import SharedModels

extension ConversationViewModel {
    /// The name and web link of the conversation, which show nothing to people without access to it.
    var webLink: SharedWebLink? {
        ArtemisWebLinks(session: userSession).map { webLinks in
            SharedWebLink(title: conversation.baseConversation.conversationName,
                          url: webLinks.conversation(id: conversation.id, courseId: course.id))
        }
    }

    /// - Parameter threadMessageId: The message that an answer belongs to.
    func share(of message: BaseMessage, threadMessageId: Int64?) -> MessageShare? {
        ArtemisWebLinks(session: userSession).map { webLinks in
            MessageShare(message: message,
                         threadMessageId: threadMessageId,
                         conversation: conversation,
                         courseId: course.id,
                         webLinks: webLinks)
        }
    }
}
