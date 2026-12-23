import Navigation
import SharedModels
import SwiftUI

extension EnvironmentValues {
    /// The message whose thread is shown. The answers below need it for the links to them.
    @Entry var threadMessageId: Int64?
}

/// What can be shared and copied of a message.
struct MessageShareSection: View {
    @Environment(\.threadMessageId) private var threadMessageId
    let viewModel: ConversationViewModel
    let message: BaseMessage?
    /// Whether the actions are one menu, for a place without room for a row each.
    let isMenu: Bool

    var body: some View {
        if let message, let share = viewModel.share(of: message, threadMessageId: threadMessageId) {
            if isMenu {
                MessageShareMenu(share: share, didCopy: closeActions)
            } else {
                MessageShareRows(share: share, didCopy: closeActions)
            }
        }
    }

    private func closeActions() {
        viewModel.selectedMessageId = nil
    }
}

private struct MessageShareRows: View {
    let share: MessageShare
    let didCopy: () -> Void

    @State private var textQuestion = PrivateShareQuestion<MessageShare.Content>()
    @State private var linkQuestion = PrivateShareQuestion<MessageShare.Content>()

    var body: some View {
        if let text = share.text {
            MessageShareButton(content: .text(text), share: share, question: $textQuestion)
                .privateShareQuestion($textQuestion) { MessageShareLink(content: $0, subject: share.subject) }
        }
        if let link = share.link {
            CopyLinkButton(link: link, didCopy: didCopy)
        }
        if !share.links.isEmpty {
            Menu(.linksInMessage, systemImage: "list.bullet") {
                MessageLinkSections(share: share, question: $linkQuestion, didCopy: didCopy)
                    .labelStyle(.titleAndIcon)
            }
            .menuStyle(.button)
            .privateShareQuestion($linkQuestion) { MessageShareLink(content: $0, subject: share.subject) }
        }
    }
}

private struct MessageShareMenu: View {
    let share: MessageShare
    let didCopy: () -> Void

    @State private var question = PrivateShareQuestion<MessageShare.Content>()

    var body: some View {
        if share.text != nil || share.link != nil {
            Menu(.share, systemImage: "square.and.arrow.up") {
                Group {
                    if let text = share.text {
                        MessageShareButton(content: .text(text), share: share, question: $question)
                    }
                    if let link = share.link {
                        CopyLinkButton(link: link, didCopy: didCopy)
                    }
                    MessageLinkSections(share: share, question: $question, didCopy: didCopy)
                }
                .labelStyle(.titleAndIcon)
            }
            .privateShareQuestion($question) { MessageShareLink(content: $0, subject: share.subject) }
        }
    }
}

private struct MessageLinkSections: View {
    let share: MessageShare
    @Binding var question: PrivateShareQuestion<MessageShare.Content>
    let didCopy: () -> Void

    var body: some View {
        ForEach(share.links, id: \.self) { link in
            Section {
                MessageShareButton(content: .link(link), share: share, question: $question)
                CopyLinkButton(link: link, didCopy: didCopy)
            } header: {
                Text(verbatim: link.absoluteString)
            }
        }
    }
}

private struct CopyLinkButton: View {
    let link: URL
    let didCopy: () -> Void

    var body: some View {
        Button(.copyLink, systemImage: "link") {
            UIPasteboard.general.string = link.absoluteString
            didCopy()
        }
    }
}

/// Opens the share sheet, or the question before it for content of a private conversation.
private struct MessageShareButton: View {
    let content: MessageShare.Content
    let share: MessageShare
    @Binding var question: PrivateShareQuestion<MessageShare.Content>

    var body: some View {
        if share.needsQuestion {
            Button(.share, systemImage: "square.and.arrow.up") {
                question.ask(for: content)
            }
        } else {
            MessageShareLink(content: content, subject: share.subject)
        }
    }
}

private struct MessageShareLink: View {
    let content: MessageShare.Content
    let subject: String

    var body: some View {
        switch content {
        case let .text(text):
            ShareLink(item: text, subject: Text(verbatim: subject)) { label }
        case let .link(url):
            ShareLink(item: url) { label }
        }
    }

    private var label: some View {
        Label(.share, systemImage: "square.and.arrow.up")
    }
}
