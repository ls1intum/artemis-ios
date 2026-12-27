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
    typealias ConversationsLoader = (_ courseId: Int) async -> DataState<[Conversation]>

    let path: ThreadPath
    var message: DataState<BaseMessage>

    @ObservationIgnored private(set) var socketTask: Task<Void, Never>?
    @ObservationIgnored private(set) var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var socketSubscription: SocketSubscription?
    private let loader: MessageLoader
    private let conversationsLoader: ConversationsLoader
    /// The conversation of the path, or the loaded one if the path only knows its id and name.
    private var conversation: Conversation
    @ObservationIgnored private var conversationViewModel: ConversationViewModel?
    /// Increases when a load starts or the shown message is deleted, so that only the latest load shows its result and
    /// a load that started before a deletion cannot restore the message.
    private var loadGeneration = 0

    init(path: ThreadPath,
         loader: @escaping MessageLoader = MessagesServiceFactory.shared.getMessage(with:for:and:),
         conversationsLoader: @escaping ConversationsLoader = MessagesServiceFactory.shared.getConversations(for:),
         subscribeToSocket: Bool = true) {
        self.path = path
        self.message = .loading
        self.loader = loader
        self.conversationsLoader = conversationsLoader
        self.conversation = path.conversation

        if subscribeToSocket {
            subscribeToUpdates()
            listen(toConnectionEvents: SocketConnectionHandler.shared.connectionEvents())
        }
    }

    deinit {
        socketTask?.cancel()
        reconnectTask?.cancel()
    }

    /// The model of the thread's conversation. It is created once, because the view asks for it again whenever the
    /// message changes, and a new model would not show the queued replies of the thread.
    func conversationViewModel(course: CourseForOverviewDTO) -> ConversationViewModel {
        if let conversationViewModel {
            return conversationViewModel
        }
        let model = ConversationViewModel(course: course, conversation: conversation, skipLoadingData: true)
        conversationViewModel = model
        return model
    }

    /// Loads the channel of a thread that was opened from a link or a bookmark, because only the server knows whether
    /// it is public.
    func loadChannel() async {
        guard let channel = conversation.baseConversation as? Channel, channel.isPublic == nil,
              let loaded = await conversationsLoader(path.coursePath.id).value?.first(where: { $0.id == channel.id }) else {
            return
        }
        conversation = loaded
        // An update that arrived meanwhile is newer.
        if (conversationViewModel?.conversation.baseConversation as? Channel)?.isPublic == nil {
            conversationViewModel?.conversation = loaded
        }
    }

    @MainActor
    func loadMessage() async {
        loadGeneration += 1
        let generation = loadGeneration
        let result = await loader(path.postId, path.coursePath.id, path.conversation.id)
        guard generation == loadGeneration else {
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

    /// Loads the message with its answers again after every reconnect reported by `events`, until the stream ends,
    /// because answers, edits and deletions sent while the websocket was down never arrive.
    func listen(toConnectionEvents events: AsyncStream<ArtemisStompConnectionEvent>) {
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            for await _ in StompReconnects(events: events) {
                guard let self else {
                    return
                }
                await reloadMessageSilently()
            }
        }
    }

    /// Replaces the shown message with the server's, keeping it if the request fails, because a reload the user did not
    /// ask for should not turn the thread into an error. A message that no longer exists becomes unavailable, as on a
    /// deletion over the websocket.
    private func reloadMessageSilently() async {
        loadGeneration += 1
        let generation = loadGeneration
        let result = await loader(path.postId, path.coursePath.id, path.conversation.id)
        guard generation == loadGeneration, message.acceptsReloadResult else {
            return
        }
        switch result {
        case .loading:
            break
        case .failure(let error) where error.isMessageUnavailable:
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
            socketSubscription = socketConnection.subscribeToChannelNotifications(courseId: path.coursePath.id)
        } else if let id = UserSessionFactory.shared.user?.id {
            socketSubscription = socketConnection.subscribeToConversationNotifications(userId: id)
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
                loadGeneration += 1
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
