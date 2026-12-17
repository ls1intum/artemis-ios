//
//  PathViewModels.swift
//
//
//  Created by Nityananda Zbil on 05.03.24.
//

import APIClient
import Common
import Extensions
import Navigation
import SharedModels
import SharedServices
import SwiftUI
import SwiftyBeaver
import UserStore

@MainActor
@Observable
final class ConversationPathViewModel {
    let path: ConversationPath
    var conversation: DataState<Conversation>

    private let messagesService: MessagesService

    init(path: ConversationPath, messagesService: MessagesService = MessagesServiceFactory.shared) {
        self.path = path
        self.conversation = path.conversation.map(DataState.done) ?? .loading

        self.messagesService = messagesService
    }

    func reloadConversation() async {
        let result = await messagesService.getConversations(for: path.coursePath.id)
        self.conversation = result.flatMap { conversations in
            if let conversation = conversations.first(where: { $0.id == path.id }) {
                return .success(conversation)
            } else {
                return .failure(UserFacingError(title: String(localized: .conversationNotLoaded)))
            }
        }
    }

    func loadConversation() async {
        // If conversation is loaded already, skip
        switch conversation {
        case .done:
            return
        default:
            break
        }
        await reloadConversation()
    }
}

@MainActor
@Observable
final class ThreadPathViewModel {
    typealias MessageLoader = (_ messageId: Int64, _ courseId: Int, _ conversationId: Int64) async -> DataState<Message>

    let path: ThreadPath
    var message: DataState<BaseMessage>

    @ObservationIgnored private(set) var socketTask: Task<Void, Never>?
    @ObservationIgnored private(set) var reconnectTask: Task<Void, Never>?
    private let loader: MessageLoader
    /// Counts deletions of the shown message, so a load that started before a deletion cannot restore it.
    private var deletions = 0

    init(path: ThreadPath,
         loader: @escaping MessageLoader = MessagesServiceFactory.shared.getMessage(with:for:and:),
         subscribeToSocket: Bool = true) {
        self.path = path
        self.message = .loading
        self.loader = loader

        if subscribeToSocket {
            subscribeToUpdates()
            listen(toConnectionEvents: SocketConnectionHandler.shared.connectionEvents())
        }
    }

    deinit {
        socketTask?.cancel()
        reconnectTask?.cancel()
    }

    @MainActor
    func loadMessage() async {
        let deletionsBeforeLoading = deletions
        let result = await loader(path.postId, path.coursePath.id, path.conversation.id)
        guard deletions == deletionsBeforeLoading else {
            return
        }
        // Assigning directly does not work due to BaseMessage and Message not being the same
        switch result {
        case .loading:
            message = .loading
        case .failure(let error):
            message = .failure(error: error)
        case .done(let response):
            message = .done(response: response)
        }
    }

    /// Loads the message with its answers again after every reconnect reported by `events`, until the stream ends.
    ///
    /// Answers, edits and deletions sent while the websocket was down never arrive. The first connection is no
    /// reconnect: the message loads when the thread appears.
    func listen(toConnectionEvents events: AsyncStream<ArtemisStompConnectionEvent>) {
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            var hasLostConnection = false
            for await event in events {
                switch event {
                case .disconnected:
                    hasLostConnection = true
                case .connected:
                    guard hasLostConnection else {
                        continue
                    }
                    hasLostConnection = false
                    guard let self else {
                        return
                    }
                    await reloadMessageSilently()
                }
            }
        }
    }

    /// Replaces the shown message with the server's, keeping it if the request fails, because a reload the user did not
    /// ask for should not turn the thread into an error. A message that no longer exists becomes unavailable, as on a
    /// deletion over the websocket.
    private func reloadMessageSilently() async {
        let deletionsBeforeLoading = deletions
        let result = await loader(path.postId, path.coursePath.id, path.conversation.id)
        guard deletions == deletionsBeforeLoading, message.acceptsReloadResult else {
            return
        }
        switch result {
        case .loading:
            break
        case .failure(let error) where error.isMessageUnavailable:
            deletions += 1
            message = .failure(error: error)
        case .failure(let error):
            log.error(error)
        case .done(let response):
            message = .done(response: response)
        }
    }

    /// Ensure we receive updates to the displayed message
    private func subscribeToUpdates() {
        let socketConnection = SocketConnectionHandler.shared
        listen(to: socketConnection.messages())

        if path.conversation.baseConversation.type == .channel,
           let channel = path.conversation.baseConversation as? Channel,
           channel.isCourseWide == true {
            socketConnection.subscribeToChannelNotifications(courseId: path.coursePath.id)
        } else if let id = UserSessionFactory.shared.user?.id {
            socketConnection.subscribeToConversationNotifications(userId: id)
        }
    }

    /// Applies the messages of this conversation that arrive on `messages` until the stream ends.
    func listen(to messages: AsyncStream<MessageWebsocketDTO>) {
        socketTask?.cancel()
        socketTask = Task { @MainActor [weak self] in
            for await messageWebsocketDTO in messages {
                guard let self else {
                    return
                }
                onMessageReceived(messageWebsocketDTO: messageWebsocketDTO)
            }
        }
    }

    @MainActor
    private func onMessageReceived(messageWebsocketDTO: MessageWebsocketDTO) {
        // Guard message corresponds to conversation
        guard messageWebsocketDTO.post.conversation?.id == path.conversation.id else {
            return
        }
        handle(messageWebsocketDTO)
    }

    @MainActor
    func handle(_ messageWebsocketDTO: MessageWebsocketDTO) {
        switch messageWebsocketDTO.action {
        case .update:
            handle(update: messageWebsocketDTO.post)
        case .delete:
            if messageWebsocketDTO.post.id == path.postId {
                deletions += 1
                message = .failure(error: .messageUnavailable)
            }
        default:
            return
        }
    }

    private func handle(update message: Message) {
        if message.id == path.postId, let oldMessage = self.message.value {
            // We do not get `authorRole` via websockets, thus we need to manually keep it
            var newMessage = message
            newMessage.authorRole = newMessage.authorRole ?? oldMessage.authorRole
            // Same for answers
            newMessage.answers = newMessage.answers?.map { answer in
                var newAnswer = answer
                let oldAnswer = (oldMessage as? Message)?.answers?.first { $0.id == answer.id }
                newAnswer.authorRole = newAnswer.authorRole ?? oldAnswer?.authorRole
                return newAnswer
            }
            self.message = .done(response: newMessage)
        }
    }
}
