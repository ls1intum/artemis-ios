//
//  ConversationDaySection.swift
//
//
//  Created by Nityananda Zbil on 07.03.24.
//

import Common
import DesignLibrary
import Navigation
import SharedModels
import SwiftUI

struct ConversationDaySection: View {
    @Environment(\.availableTabs) private var tabs
    @Bindable var viewModel: ConversationViewModel

    let day: Date
    let messages: [Message]
    var conversationPath: ConversationPath {
        ConversationPath(conversation: viewModel.conversation, coursePath: CoursePath(course: viewModel.course, tabs: tabs))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(day, formatter: DateFormatter.dateOnly)
                .font(.headline)
                .padding(.vertical, .m)
                .padding(.horizontal, .l)
            Divider()
                .padding(.horizontal, .l)
                .padding(.bottom, .s)
            let lastReadDate = conversationPath.conversation?.baseConversation.lastReadDate
            let userId = viewModel.userSession.user?.id
            ForEach(Array(messages.enumerated()), id: \.1.id) { index, message in
                let needsRoundedCorners = !(messages[safe: index + 1]?.isContinuation(of: message, lastReadDate: lastReadDate, userId: userId) ?? false)
                MessageCellWrapper(
                    viewModel: viewModel,
                    day: day,
                    message: message,
                    conversationPath: conversationPath,
                    isHeaderVisible: !message.isContinuation(of: messages[safe: index - 1], lastReadDate: lastReadDate, userId: userId),
                    roundBottomCorners: needsRoundedCorners)
                .id(message.id)
            }
        }
        .scrollTargetLayout()
        // We have to reload this view when a message is deleted
        // to ensure that continuing messages are correctly (un)merged
        .id(messages)
    }
}

private struct MessageCellWrapper: View {
    @Bindable var viewModel: ConversationViewModel

    let day: Date
    let message: Message
    let conversationPath: ConversationPath
    let isHeaderVisible: Bool
    let roundBottomCorners: Bool

    private var messageBinding: Binding<DataState<BaseMessage>> {
        Binding {
            if let index = viewModel.messages.firstIndex(of: .of(id: message.id)) {
                return .done(response: viewModel.messages[index].rawValue)
            } else {
                return .loading
            }
        } set: { value in
            if let message = value.value as? Message {
                viewModel.messages.update(with: .message(message))
            }
        }
    }

    var body: some View {
        MessageCell(
            conversationViewModel: viewModel,
            message: messageBinding,
            conversationPath: conversationPath,
            isHeaderVisible: isHeaderVisible,
            roundBottomCorners: roundBottomCorners)
    }
}

#Preview {
    ConversationDaySection(
        viewModel: {
            let viewModel = ConversationViewModel(
                course: MessagesServiceStub.course,
                conversation: MessagesServiceStub.conversation)
            viewModel.messages = [
                .message(MessagesServiceStub.message),
                .message(MessagesServiceStub.continuation),
                .message(MessagesServiceStub.reply)
            ]
            return viewModel
        }(),
        day: MessagesServiceStub.now,
        messages: [
            MessagesServiceStub.message,
            MessagesServiceStub.continuation,
            MessagesServiceStub.reply
        ]
    )
}
