//
//  ConversationOfflineSectionModel.swift
//
//
//  Created by Nityananda Zbil on 09.03.24.
//

import APIClient
import Common
import Foundation
import SharedModels
import SwiftyBeaver
import UserStore

@MainActor
struct ConversationOfflineSectionModelDelegate {
    let didSendOfflineMessage: @MainActor (ConversationOfflineMessageModel) async -> Void
    /// Whether the login session that queued the messages is still the current one.
    let isSessionCurrent: @MainActor () -> Bool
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
    /// Whether a send of the message is running. The send on appear, the retry and the resend after a reconnect
    /// share it, so the message is never sent twice at once.
    @ObservationIgnored private(set) var isSending = false

    var retryButtonAction: (() -> Void)? {
        if taskDidFail {
            return {
                // The flag of the running send also guards the retry, so the task stays the one that is sending.
                guard !self.isSending else {
                    log.verbose("In progress")
                    return
                }
                self.task = Task {
                    await self.sendMessage()
                    // The message may fail again, and the user then sends it once more.
                    self.task = nil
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
    private let connectionStates: @MainActor () -> AsyncStream<ArtemisStompConnectionState>

    init(
        course: CourseForOverviewDTO,
        conversation: Conversation,
        message: ConversationOfflineMessageModel,
        messageQueue: ArraySlice<ConversationOfflineMessageModel>,
        delegate: ConversationOfflineSectionModelDelegate,
        messagesService: MessagesService = MessagesServiceFactory.shared,
        sessionID: UUID?,
        connectionStates: @escaping @MainActor () -> AsyncStream<ArtemisStompConnectionState> = {
            SocketConnectionHandler.shared.connectionStates()
        }
    ) {
        self.course = course
        self.conversation = conversation
        self.message = message
        self.messageQueue = messageQueue
        self.delegate = delegate
        self.messagesService = messagesService
        self.sessionID = sessionID
        self.connectionStates = connectionStates
    }

    /// Sends the queued message only with the credentials of the session that queued it, which `APIClient` checks
    /// right before the request, so it is never posted under the next account.
    func sendMessage() async {
        guard !isSending else {
            log.verbose("In progress")
            return
        }
        isSending = true
        defer {
            isSending = false
        }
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

    /// Sends the message again when the websocket connects after it was not connected, because a send that failed
    /// while offline would otherwise wait for a tap on retry. Only this message, the first of the queue, is sent; the
    /// next one follows once it has left the queue, which keeps the order. Follows the connection state until the
    /// calling task is cancelled.
    func resendAfterReconnects() async {
        var wasConnected: Bool?
        for await state in connectionStates() {
            let isConnected = state == .connected
            defer {
                wasConnected = isConnected
            }
            // The first state is the current one, not a change; the send on appear covers it.
            guard isConnected, wasConnected == false, taskDidFail else {
                continue
            }
            // A message of an ended session is dropped, like every other write of that session.
            guard delegate.isSessionCurrent() else {
                return
            }
            await sendMessage()
        }
    }
}

// MARK: - ConversationViewModel+ConversationOfflineSectionModelDelegate

extension ConversationOfflineSectionModelDelegate {
    init(_ conversationViewModel: ConversationViewModel) {
        self.didSendOfflineMessage = { message in
            conversationViewModel.removeSentOfflineMessage(message)
        }
        self.isSessionCurrent = {
            conversationViewModel.loginSession.performIfCurrent(conversationViewModel.sessionID) { true } ?? false
        }
    }
}
