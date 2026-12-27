import Navigation
import SharedModels

extension ConversationViewModel {
    /// The name and web link of the conversation.
    var webLink: SharedWebLink? {
        ArtemisWebLinks(session: userSession).map { webLinks in
            SharedWebLink(title: conversation.baseConversation.conversationName,
                          url: webLinks.conversation(id: conversation.id, courseId: course.id))
        }
    }

    /// Whether the user is asked before the link leaves the app. The link shows nothing to people without access, but the
    /// name of a private conversation can tell who its members are.
    var asksBeforeSharingLink: Bool {
        conversation.isPrivate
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
