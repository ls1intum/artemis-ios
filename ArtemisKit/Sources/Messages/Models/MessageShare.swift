import Foundation
import Navigation
import SharedModels

/// What a message gives to other apps.
struct MessageShare {
    enum Content: Equatable {
        case text(String)
        case link(URL)
    }

    static let maximumLinks = 5

    /// The readable text of the message followed by its web link. `nil` if the message has no text of its own, as when
    /// another message is forwarded without a comment.
    let text: String?
    /// The web link of the message. `nil` for a message that is not on the server yet.
    let link: URL?
    /// The first web links and references in the message.
    let links: [URL]
    let subject: String
    /// Whether the user has to confirm that the content leaves a conversation that only its members can see.
    let needsQuestion: Bool

    /// - Parameter threadMessageId: The message that an answer belongs to.
    init(message: BaseMessage, threadMessageId: Int64?, conversation: Conversation, courseId: Int, webLinks: ArtemisWebLinks) {
        let link: URL? = switch message {
        case is Message:
            webLinks.message(id: message.id, conversationId: conversation.id, courseId: courseId)
        case is AnswerMessage:
            threadMessageId.map {
                webLinks.answer(id: message.id, messageId: $0, conversationId: conversation.id, courseId: courseId)
            }
        default:
            nil
        }
        let segments = MessageSegments(markdown: message.content ?? "", courseId: courseId, webLinks: webLinks)
        let text = segments.readableText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.text = text.isEmpty ? nil : [text, link?.absoluteString].compactMap(\.self).joined(separator: "\n\n")
        self.link = link
        self.links = Array(segments.links.prefix(Self.maximumLinks))
        self.subject = conversation.baseConversation.conversationName
        self.needsQuestion = conversation.isPrivate
    }
}
