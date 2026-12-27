import Navigation
import SwiftUI

/// Shares the name and the web link of the conversation from its menu. A private conversation asks first.
struct ConversationShareButton: View {
    let viewModel: ConversationViewModel
    @Binding var question: PrivateShareQuestion<SharedWebLink>

    var body: some View {
        if let link = viewModel.webLink {
            if viewModel.asksBeforeSharingLink {
                Button(.shareConversationLink, systemImage: "square.and.arrow.up") {
                    question.ask(for: link)
                }
            } else {
                ConversationShareLink(link: link, title: .shareConversationLink)
            }
        }
    }
}

struct ConversationShareLink: View {
    let link: SharedWebLink
    let title: LocalizedStringResource

    var body: some View {
        ShareLink(item: link.text, subject: Text(verbatim: link.title ?? "")) {
            Label(title, systemImage: "square.and.arrow.up")
        }
    }
}
