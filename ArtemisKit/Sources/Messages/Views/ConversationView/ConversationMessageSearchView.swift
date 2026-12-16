import RswiftResources
import SharedModels
import SwiftUI

/// A sheet that searches the messages of the open conversation. A result opens the thread of its message.
struct ConversationMessageSearchView: View {
    @Environment(\.dismiss) private var dismiss

    @State var viewModel: ConversationMessageSearchViewModel

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(R.string.localizable.searchConversationMessages())
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $viewModel.searchText,
                            placement: .navigationBarDrawer(displayMode: .always),
                            prompt: R.string.localizable.searchConversationMessagesPrompt())
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(R.string.localizable.done()) {
                            dismiss()
                        }
                    }
                }
        }
    }

    @ViewBuilder private var content: some View {
        switch viewModel.state {
        case .idle:
            ContentUnavailableView(R.string.localizable.searchConversationMessages(),
                                   systemImage: "magnifyingglass",
                                   description: Text(R.string.localizable.searchConversationMessagesHint()))
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .results(messages):
            if messages.isEmpty {
                ContentUnavailableView.search(text: viewModel.searchText)
            } else {
                results(messages)
            }
        case .failed:
            ContentUnavailableView {
                Label(R.string.localizable.searchConversationMessages(), systemImage: "exclamationmark.triangle")
            } description: {
                Text(R.string.localizable.searchConversationMessagesFailed())
            } actions: {
                Button(R.string.localizable.retry()) {
                    viewModel.retry()
                }
            }
        }
    }

    private func results(_ messages: [Message]) -> some View {
        List(messages, id: \.id) { message in
            if let author = message.author, let creationDate = message.creationDate {
                MessagePreview(user: author,
                               userRole: message.authorRole,
                               content: message.content,
                               threadId: message.id,
                               creationDate: creationDate,
                               conversation: message.conversation ?? viewModel.conversation,
                               conversationName: viewModel.conversation.baseConversation.conversationName,
                               course: viewModel.course)
            }
        }
    }
}
