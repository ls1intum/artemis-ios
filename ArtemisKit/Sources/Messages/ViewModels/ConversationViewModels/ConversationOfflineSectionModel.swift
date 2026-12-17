//
//  ConversationOfflineSectionModel.swift
//
//
//  Created by Nityananda Zbil on 09.03.24.
//

import Common
import Foundation
import SharedModels
import SwiftyBeaver
import UserStore

@MainActor
struct ConversationOfflineSectionModelDelegate {
    let didSendOfflineMessage: @MainActor (ConversationOfflineMessageModel) async -> Void
}

@MainActor
@Observable
final class ConversationOfflineSectionModel {
    let course: CourseForOverviewDTO
    let conversation: Conversation
    let message: ConversationOfflineMessageModel
    let messageQueue: ArraySlice<ConversationOfflineMessageModel>

    private(set) var task: Task<Void, Error>?
    private(set) var taskDidFail = false

    var retryButtonAction: (() -> Void)? {
        if taskDidFail {
            return {
                if self.task != nil {
                    log.verbose("In progress")
                } else {
                    self.task = Task {
                        await self.sendMessage()
                        // The message may fail again, and the user then sends it once more.
                        self.task = nil
                    }
                }
            }
        } else {
            return nil
        }
    }

    private let delegate: ConversationOfflineSectionModelDelegate
    private let messagesService: MessagesService
    /// The login session that queued the message.
    private let sessionID: UUID?

    init(
        course: CourseForOverviewDTO,
        conversation: Conversation,
        message: ConversationOfflineMessageModel,
        messageQueue: ArraySlice<ConversationOfflineMessageModel>,
        delegate: ConversationOfflineSectionModelDelegate,
        messagesService: MessagesService = MessagesServiceFactory.shared,
        sessionID: UUID?
    ) {
        self.course = course
        self.conversation = conversation
        self.message = message
        self.messageQueue = messageQueue
        self.delegate = delegate
        self.messagesService = messagesService
        self.sessionID = sessionID
    }

    /// Sends the queued message only with the credentials of the session that queued it, which `APIClient` checks
    /// right before the request, so it is never posted under the next account.
    func sendMessage() async {
        let result = await UserSession.withRequiredSession(sessionID) {
            await messagesService.sendMessage(for: course.id, conversation: conversation, content: message.text, hasForwardedMessages: nil)
        }
        switch result {
        case .loading:
            break
        case .done:
            await delegate.didSendOfflineMessage(message)
        case .failure:
            taskDidFail = true
        }
    }
}

// MARK: - ConversationViewModel+ConversationOfflineSectionModelDelegate

extension ConversationOfflineSectionModelDelegate {
    init(_ conversationViewModel: ConversationViewModel) {
        self.didSendOfflineMessage = { message in
            conversationViewModel.removeSentOfflineMessage(message)
        }
    }
}
