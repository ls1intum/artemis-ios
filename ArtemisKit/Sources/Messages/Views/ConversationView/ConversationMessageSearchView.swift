import SharedModels
import SwiftUI

/// A sheet that searches the messages of the open conversation. A result opens the thread of its message.
struct ConversationMessageSearchView: View {
    @Environment(\.dismiss) private var dismiss

    @State var viewModel: ConversationMessageSearchViewModel

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(.searchConversationMessages)
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $viewModel.searchText,
                            placement: .navigationBarDrawer(displayMode: .always),
                            prompt: String(localized: .searchConversationMessagesPrompt))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(.done) {
                            dismiss()
                        }
                    }
                }
        }
    }

    @ViewBuilder private var content: some View {
        switch viewModel.state {
        case .idle:
            ContentUnavailableView(String(localized: .searchConversationMessages),
                                   systemImage: "magnifyingglass",
                                   description: Text(.searchConversationMessagesHint))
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
                Label(.searchConversationMessages, systemImage: "exclamationmark.triangle")
            } description: {
                Text(.searchConversationMessagesFailed)
            } actions: {
                Button(.retry) {
                    viewModel.retry()
                }
            }
        }
    }

    private func results(_ messages: [Message]) -> some View {
        List(messages, id: \.id) { message in
            preview(of: message)
        }
    }

    func preview(of message: Message) -> MessagePreview? {
        guard let author = message.author, let creationDate = message.creationDate else {
            return nil
        }
        // The search covers only this conversation, and the conversation inside a result has no name.
        return MessagePreview(user: author,
                              userRole: message.authorRole,
                              content: message.content,
                              threadId: message.id,
                              creationDate: creationDate,
                              conversation: viewModel.conversation,
                              conversationName: viewModel.conversation.baseConversation.conversationName,
                              course: viewModel.course)
    }
}
