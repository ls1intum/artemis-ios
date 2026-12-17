//
//  ConversationViewModel.swift
//  
//
//  Created by Sven Andabaka on 06.04.23.
//

import APIClient
import Foundation
import Common
import Extensions
import Navigation
import Notifications
import Observation
import PushNotifications
import SharedModels
import SharedServices
import SwiftyBeaver
import UserStore
import UserNotifications

@MainActor
@Observable
class ConversationViewModel: BaseViewModel {

    let course: CourseForOverviewDTO

    /// Conversations compare equal across archiving, renaming and role changes, and Observation does not report the
    /// assignment of an equal value. Every assignment is therefore reported, so that the views show such a change.
    var conversation: Conversation {
        get {
            access(keyPath: \.conversation)
            return storedConversation
        }
        set {
            withMutation(keyPath: \.conversation) {
                storedConversation = newValue
            }
        }
    }
    @ObservationIgnored private var storedConversation: Conversation

    var messages: Set<IdentifiableMessage> = []
    /// Tracks added and removed messages.
    @ObservationIgnored var diff = 0
    /// The page that `loadEarlierMessages` continues from. After a short page it steps back, so the next load retries it.
    @ObservationIgnored var page = 0
    /// The highest page loaded so far, which a reconcile fetches again.
    @ObservationIgnored var highestLoadedPage = 0
    /// Increases whenever the loaded messages are replaced as a whole, so loads that started before are dropped.
    @ObservationIgnored var loadGeneration = 0

    var forwardedSourcePosts: [ForwardedMessagesGroupDTO] = []

    var offlineMessages: [ConversationOfflineMessageModel] = []
    /// The queued replies of the threads shown with this model, by post.
    var offlineAnswers: [Int64: [MessageOfflineAnswerModel]] = [:]

    var filter: MessageRequestFilter = .init() {
        didSet {
            isLoadingMessages = true
            diff = 0
            page = 0
            highestLoadedPage = 0
            loadGeneration += 1
            Task {
                await loadMessages(keepingOldMessages: false)
            }
        }
    }
    var isConversationInfoSheetPresented = false
    var selectedMessageId: Int64? {
        didSet {
            if selectedMessageId == nil {
                messageToRevealActionsOf = nil
            }
        }
    }
    /// The selected message whose actions menu has just appeared and has to be scrolled into view by the view that shows it.
    var messageToRevealActionsOf: Int64?
    var isLoadingMessages = true

    var isAllowedToPost: Bool {
        conversation.isAllowedToPost
    }

    @ObservationIgnored var shouldScrollToId: String?
    @ObservationIgnored var socketTask: Task<Void, Never>?
    @ObservationIgnored private var socketSubscription: SocketSubscription?
    @ObservationIgnored private var membershipSubscription: SocketSubscription?
    @ObservationIgnored private(set) var ownMessageTask: Task<Void, Never>?
    @ObservationIgnored var reconnectTask: Task<Void, Never>?
    @ObservationIgnored var membershipTask: Task<Void, Never>?
    /// Whether the user no longer belongs to the conversation, because they were removed from it, it was deleted or
    /// it became hidden from them.
    var isMembershipEnded = false
    /// How many changes of this conversation the server has announced. A conversation compares equal across role
    /// changes and new or removed members, so the info sheet loads its members again when this count changes.
    var membershipRevision = 0
    /// The websocket messages that arrived while a reconcile is loading. `nil` while none is running.
    @ObservationIgnored var missedEventsDuringReconcile: [MessageWebsocketDTO]?
    /// The read of a new message that the user saw while reading this conversation, until it is sent.
    @ObservationIgnored var readTask: Task<Void, Never>?

    let messagesRepository: MessagesRepository
    let messagesService: MessagesService
    let userSession: UserSession
    let loginSession: MessagesLoginSession
    /// The login session the conversation was opened in. Its messages are only queued, sent and removed from the
    /// queue while it lasts.
    let sessionID: UUID?
    /// Whether the user reads a conversation right now, wherever it is open.
    let isReading: @MainActor (Int64) -> Bool
    /// The id of the logged-in user, whose own messages are never unread for them.
    let currentUserId: @MainActor () -> Int64?
    /// Whether this model tells the server about messages the user saw. The helper model of a thread view does not.
    let readsVisibleMessages: Bool
    private let injectedQueuedMessageService: QueuedMessageService?
    /// Sends the queued messages. Read when needed, so a model that never queues does not start the background session.
    var queuedMessageService: QueuedMessageService {
        injectedQueuedMessageService ?? QueuedMessageServiceFactory.shared
    }

    init(
        course: CourseForOverviewDTO,
        conversation: Conversation,
        messagesRepository: MessagesRepository? = nil,
        messagesService: MessagesService = MessagesServiceFactory.shared,
        userSession: UserSession = UserSessionFactory.shared,
        loginSession: MessagesLoginSession? = nil,
        queuedMessageService: QueuedMessageService? = nil,
        defaultFilter: MessageRequestFilter = .init(),
        skipLoadingData: Bool = false, // Used in case we don't need the Conversation itself (Thread view)
        isReading: @escaping @MainActor (Int64) -> Bool = { DeeplinkHandler.shared.isReading(conversationId: $0) },
        currentUserId: (@MainActor () -> Int64?)? = nil,
        readsVisibleMessages: Bool? = nil,
        subscribeToSocket: Bool = true
    ) {
        self.course = course
        self.storedConversation = conversation
        self.filter = defaultFilter

        self.messagesRepository = messagesRepository ?? .shared
        self.messagesService = messagesService
        self.userSession = userSession
        self.loginSession = loginSession ?? userSession
        self.sessionID = self.loginSession.sessionID
        self.isReading = isReading
        self.currentUserId = currentUserId ?? { userSession.user?.id }
        self.readsVisibleMessages = readsVisibleMessages ?? !skipLoadingData
        self.injectedQueuedMessageService = queuedMessageService

        super.init()

        if subscribeToSocket {
            subscribeToConversationTopic()
        } else {
            listenForOwnMessages()
        }
        fetchOfflineMessages()
        // Observed synchronously, so a sent message leaves the lists before a view can show its removed model.
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(queuedMessagesDidChange),
                                               name: .queuedMessagesDidChange,
                                               object: nil)

        if skipLoadingData {
            return
        }

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(updateFavorites(notification:)),
                                               name: .favoriteConversationChanged,
                                               object: nil)

        listen(toConnectionEvents: SocketConnectionHandler.shared.connectionEvents())
        Task {
            await loadMessages()
            await removeAssociatedNotifications()
        }
    }

    deinit {
        readTask?.cancel()
        socketTask?.cancel()
        ownMessageTask?.cancel()
        reconnectTask?.cancel()
        membershipTask?.cancel()
    }

    /// Applies the messages of this conversation that arrive on `messages` until the stream ends.
    func listen(to messages: AsyncStream<MessageWebsocketDTO>) {
        socketTask?.cancel()
        readTask?.cancel()
        readTask = nil
        socketTask = Task { [weak self] in
            for await messageWebsocketDTO in messages {
                guard let self else {
                    return
                }
                onMessageReceived(messageWebsocketDTO: messageWebsocketDTO)
                // Only messages that arrive live are seen now; replayed and own messages are not.
                readIfReading(messageWebsocketDTO)
            }
        }
    }

    /// Saves changes to offline saved data. Call this whenever the view is dismissed.
    func saveContext() {
        messagesRepository.save()
    }
}

// MARK: - Internal

extension ConversationViewModel {

    func makeMessageComposer() -> SendMessageViewModel {
        SendMessageViewModel(
            course: course,
            conversation: conversation,
            configuration: .message,
            delegate: SendMessageViewModelDelegate(self),
            messagesRepository: messagesRepository,
            messagesService: messagesService,
            userSession: userSession,
            loginSession: loginSession)
    }

    /// Loads the queued replies of the thread of `postId`, which the thread then shows.
    func fetchOfflineAnswers(of postId: Int64) {
        guard let host = userSession.institution?.baseURL?.host() else {
            log.verbose("Host is nil")
            return
        }
        do {
            offlineAnswers[postId] = try messagesRepository.fetchMessageOfflineAnswers(
                host: host, courseId: course.id, conversationId: Int(conversation.id), messageId: Int(postId))
        } catch {
            log.error(error)
        }
    }

    // MARK: Load

    /// Applies `missedEvents` without loading forwarded previews, which the caller loads silently once afterwards.
    func replay(_ missedEvents: [MessageWebsocketDTO]) {
        missedEvents.forEach { onMessageReceived(messageWebsocketDTO: $0, loadingForwardedMessages: false) }
    }

    func loadMessage(messageId: Int64) async -> DataState<Message> {
        let result = await messagesService.getMessage(with: messageId, for: course.id, and: conversation.id)
        return result
    }

    func loadAnswerMessage(answerMessageId: Int64) async -> DataState<AnswerMessage> {
        // MessagesService exposes answers through their parent posts in the current page.
        let result = await messagesService.getMessages(for: course.id, and: conversation.id, filter: filter, page: page)
        return result.flatMap { messages in
            guard let message = messages.first(where: { $0.answers?.contains(where: { $0.id == answerMessageId }) ?? false }),
                  let answerMessage = message.answers?.first(where: { $0.id == answerMessageId }) else {
                return .failure(UserFacingError(title: String(localized: .messageCouldNotBeLoadedError)))
            }
            return .success(answerMessage)
        }
    }

    /// Removes all push notifications corresponding to this conversation
    func removeAssociatedNotifications() async {
        let notifications = await UNUserNotificationCenter.current().deliveredNotifications()
            .filter {
                guard let conversationId = PushNotificationResponseHandler.getConversationId(from: $0.request.content.userInfo) else {
                    return false
                }
                return conversationId == conversation.id
            }
            .map {
                $0.request.identifier
            }
        await NotificationBadge().remove(notifications)
    }
}

// MARK: - Private

private extension ConversationViewModel {

    // MARK: Initializer

    func subscribeToConversationTopic() {
        let socketConnection = SocketConnectionHandler.shared
        listen(to: socketConnection.messages())
        listen(toMembershipChanges: socketConnection.conversations(courseId: course.id))
        if let id = userSession.user?.id {
            // The conversation can be opened from another tab, before the conversation list has subscribed.
            membershipSubscription = socketConnection.subscribeToMembershipNotifications(courseId: course.id, userId: id)
        }

        if conversation.baseConversation.type == .channel,
           let channel = conversation.baseConversation as? Channel,
           channel.isCourseWide == true {
            socketSubscription = socketConnection.subscribeToChannelNotifications(courseId: course.id)
        } else if let id = userSession.user?.id {
            socketSubscription = socketConnection.subscribeToConversationNotifications(userId: id)
        }

        listenForOwnMessages()
    }

    /// Shows the messages that this user sends, without waiting for the websocket to deliver them.
    func listenForOwnMessages() {
        ownMessageTask = Task { [weak self] in
            for await notification in NotificationCenter.default.notifications(named: .newMessageSent) {
                guard let self else {
                    return
                }
                guard let message = notification.userInfo?["message"] as? Message else {
                    continue
                }
                onMessageReceived(messageWebsocketDTO: .init(post: message, action: .create, notification: nil))
            }
        }
    }

    func fetchOfflineMessages() {
        if let host = userSession.institution?.baseURL?.host() {
            do {
                self.offlineMessages = try messagesRepository.fetchConversationOfflineMessages(
                    host: host, courseId: course.id, conversationId: Int(conversation.id)
                )
            } catch {
                log.error(error)
            }
        } else {
            log.verbose("Host is nil")
        }
    }

    // MARK: Receive message

    func onMessageReceived(messageWebsocketDTO: MessageWebsocketDTO, loadingForwardedMessages: Bool = true) {
        // Guard message corresponds to conversation
        guard messageWebsocketDTO.post.conversation?.id == conversation.id else {
            return
        }
        missedEventsDuringReconcile?.append(messageWebsocketDTO)
        switch messageWebsocketDTO.action {
        case .create:
            handle(new: messageWebsocketDTO.post, loadingForwardedMessages: loadingForwardedMessages)
        case .update:
            handle(update: messageWebsocketDTO.post)
        case .delete:
            handle(delete: messageWebsocketDTO.post)
        default:
            return
        }
    }

    func handle(new message: Message, loadingForwardedMessages: Bool = true) {
        // Only insert message if it matches current filter
        guard filter.messageMatchesSelectedFilter(message) else {
            return
        }
        shouldScrollToId = message.id.description
        let (inserted, _) = messages.insert(.message(message))
        if inserted {
            diff += 1
        }
        guard loadingForwardedMessages else {
            return
        }
        Task {
            await loadForwardedMessages()
        }
    }

    func handle(update message: Message) {
        shouldScrollToId = nil
        if messages.contains(.of(id: message.id)) {
            let oldMessage = messages.first { $0.id == message.id }

            // We do not get `authorRole` via websockets, thus we need to manually keep it
            var newMessage = message
            newMessage.authorRole = newMessage.authorRole ?? oldMessage?.rawValue.authorRole
            // Same for answers
            newMessage.answers = newMessage.answers?.map { answer in
                var newAnswer = answer
                let oldAnswer = oldMessage?.rawValue.answers?.first { $0.id == answer.id }
                newAnswer.authorRole = newAnswer.authorRole ?? oldAnswer?.authorRole
                return newAnswer
            }

            // If message no longer matches filter, remove it
            if !filter.messageMatchesSelectedFilter(newMessage) {
                handle(delete: message)
                return
            }

            messages.update(with: .message(newMessage))
        }
    }

    func handle(delete message: Message) {
        shouldScrollToId = nil
        let equal = messages.remove(.message(message))
        if equal != nil {
            diff -= 1
        }
    }

    @objc
    private func queuedMessagesDidChange(notification: Foundation.Notification) {
        fetchOfflineMessages()
        offlineAnswers.keys.forEach(fetchOfflineAnswers(of:))
    }

    // Change favorites
    @objc
    private func updateFavorites(notification: Foundation.Notification) {
        let isFavorite = notification.userInfo?[conversation.id] as? Bool ?? conversation.baseConversation.isFavorite
        if var convo = conversation.baseConversation as? Channel {
            convo.isFavorite = isFavorite
            conversation = .channel(conversation: convo)
        } else if var convo = conversation.baseConversation as? GroupChat {
            convo.isFavorite = isFavorite
            conversation = .groupChat(conversation: convo)
        } else if var convo = conversation.baseConversation as? OneToOneChat {
            convo.isFavorite = isFavorite
            conversation = .oneToOneChat(conversation: convo)
        }
    }
}
