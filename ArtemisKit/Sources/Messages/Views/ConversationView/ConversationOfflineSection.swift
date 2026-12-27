//
//  ConversationOfflineSection.swift
//
//
//  Created by Nityananda Zbil on 10.03.24.
//

import Common
import SharedModels
import SwiftData
import SwiftUI

/// The queued messages of a conversation, or the queued replies of a thread. The queued message service sends them;
/// a message that failed finally shows its author and a button to send it again.
struct ConversationOfflineSection<Queued: QueuedMessage & PersistentModel>: View {
    @Bindable var conversationViewModel: ConversationViewModel
    let messages: [Queued]

    var body: some View {
        Group {
            ForEach(messages) { message in
                MessageCell(
                    conversationViewModel: conversationViewModel,
                    message: Binding.constant(DataState<BaseMessage>.done(response: OfflineMessageOrAnswer(message))),
                    conversationPath: nil,
                    isHeaderVisible: message.hasFailedFinally,
                    roundBottomCorners: message.hasFailedFinally || message == messages.last,
                    retryButtonAction: retryButtonAction(of: message)
                )
            }
        }
        .environment(\.isMessageOffline, true)
    }

    private func retryButtonAction(of message: Queued) -> (() -> Void)? {
        guard message.hasFailedFinally, let clientID = message.clientID else {
            return nil
        }
        return {
            Task {
                await conversationViewModel.retryQueuedMessage(clientID: clientID)
            }
        }
    }
}

extension ConversationOfflineSection where Queued == ConversationOfflineMessageModel {
    init?(_ conversationViewModel: ConversationViewModel) {
        guard !conversationViewModel.offlineMessages.isEmpty else {
            return nil
        }
        self.init(conversationViewModel: conversationViewModel, messages: conversationViewModel.offlineMessages)
    }
}
