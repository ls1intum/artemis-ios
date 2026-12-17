//
//  MessagesTabViewModel.swift
//
//
//  Created by Sven Andabaka on 03.04.23.
//

import APIClient
import Common
import Foundation
import Observation
import Navigation
import Notifications
import SharedModels
import SwiftUI
import SwiftyBeaver
import UserNotifications
import UserStore

@MainActor
@Observable
class MessagesAvailableViewModel: BaseViewModel {

    var allConversations: DataState<[Conversation]> = .loading
    var isCodeOfConductPresented = false

    var isDirectMessagingEnabled: Bool {
        course.courseInformationSharingConfiguration == .communicationAndMessaging
    }

    let course: CourseForOverviewDTO
    let courseId: Int

    let messagesService: MessagesService
    let userSession: UserSession
    /// The login session the list was opened in. The reads that it tells the server about are sent only inside it, so
    /// that one that is still running when the user logs in as another account is not sent with that account.
    let sessionID: UUID?
    /// Whether the user reads a conversation right now, so that its new messages are not unread.
    let isReading: @MainActor (Int64) -> Bool
    /// The id of the logged-in user, whose own messages are never unread for them.
    private let currentUserId: @MainActor () -> Int64?
    /// Numbers the reads of each conversation. A message arriving unseen takes a number too, so earlier reads lapse.
    @ObservationIgnored var readRequests: [Int64: Int] = [:]
    private let notifications: DeliveredNotifications

    @ObservationIgnored private var socketTasks: [Task<Void, Never>] = []
    @ObservationIgnored var reconnectTask: Task<Void, Never>?
    /// Counts the loads of the conversations, so that only the latest load shows its result.
    @ObservationIgnored var conversationLoads = 0
    @ObservationIgnored private var socketSubscriptions: [SocketSubscription] = []

    init(
        course: CourseForOverviewDTO,
        messagesService: MessagesService = MessagesServiceFactory.shared,
        userSession: UserSession = UserSessionFactory.shared,
        isReading: @escaping @MainActor (Int64) -> Bool = { DeeplinkHandler.shared.isReading(conversationId: $0) },
        currentUserId: (@MainActor () -> Int64?)? = nil,
        loginSession: MessagesLoginSession? = nil,
        notifications: DeliveredNotifications = UNUserNotificationCenter.current()
    ) {
        self.course = course
        self.courseId = course.id

        self.messagesService = messagesService
        self.userSession = userSession
        self.sessionID = (loginSession ?? userSession).sessionID
        self.isReading = isReading
        self.currentUserId = currentUserId ?? { userSession.user?.id }
        self.notifications = notifications

        super.init()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(updateFavorites(notification:)),
                                               name: .favoriteConversationChanged,
                                               object: nil)

        listen(toConnectionEvents: SocketConnectionHandler.shared.connectionEvents())
    }

    // The socket handler belongs to the main actor, so the model leaves on it as well.
    isolated deinit {
        socketSubscriptions.forEach {
            $0.cancel()
        }
        socketTasks.forEach {
            $0.cancel()
        }
        reconnectTask?.cancel()
    }

    func subscribeToWebsocketUpdates() {
        guard let userId = userSession.user?.id else {
            log.debug("User could not be found. Subscribe to Websocket updates not possible")
            return
        }

        guard socketTasks.isEmpty else {
            // Already subscribed
            return
        }

        let socketConnection = SocketConnectionHandler.shared

        let conversations = socketConnection.conversations(courseId: courseId)
        let messages = socketConnection.messages()
        let conversationsRead = socketConnection.conversationsRead()
        socketTasks = [
            Task { [weak self] in
                for await conversationWebsocketDTO in conversations {
                    guard let self else {
                        return
                    }
                    onConversationMembershipMessageReceived(conversationWebsocketDTO: conversationWebsocketDTO)
                }
            },
            Task { [weak self] in
                for await messageWebsocketDTO in messages {
                    guard let self else {
                        return
                    }
                    onNewSocketMessageReceived(messageWebsocketDTO: messageWebsocketDTO)
                }
            },
            Task { [weak self] in
                for await conversationReadDTO in conversationsRead {
                    guard let self else {
                        return
                    }
                    await onConversationsRead(conversationReadDTO)
                }
            }
        ]

        socketSubscriptions = [
            socketConnection.subscribeToMembershipNotifications(courseId: courseId, userId: userId),
            socketConnection.subscribeToChannelNotifications(courseId: courseId),
            socketConnection.subscribeToConversationNotifications(userId: userId),
            socketConnection.subscribeToReadNotifications(courseId: courseId, userId: userId)
        ]
    }

    func loadConversations() async {
        conversationLoads += 1
        let load = conversationLoads
        let result = await messagesService.getConversations(for: courseId)
        guard load == conversationLoads else {
            return
        }
        allConversations = result
    }

    @objc
    private func updateFavorites(notification: Foundation.Notification) {
        // User Info contains:
        // - Key: Conversation ID
        // - Value: New Value for isFavorite
        notification.userInfo?.forEach { id, isFavorite in
            guard let id = id as? Int64,
                  let isFavorite = isFavorite as? Bool else { return }

            // Find and update the corresponding conversation
            let updatedConversations = allConversations.value?.map { conversation in
                var newConversation = conversation
                if conversation.id == id {
                    if var convo = conversation.baseConversation as? Channel {
                        convo.isFavorite = isFavorite
                        newConversation = .channel(conversation: convo)
                    } else if var convo = conversation.baseConversation as? GroupChat {
                        convo.isFavorite = isFavorite
                        newConversation = .groupChat(conversation: convo)
                    } else if var convo = conversation.baseConversation as? OneToOneChat {
                        convo.isFavorite = isFavorite
                        newConversation = .oneToOneChat(conversation: convo)
                    }
                }
                return newConversation
            }
            allConversations = .done(response: updatedConversations ?? [])
        }
    }

    func setIsConversationFavorite(conversationId: Int64, isFavorite: Bool) async {
        isLoading = true
        let result = await messagesService.updateIsConversationFavorite(for: courseId, and: conversationId, isFavorite: isFavorite)
        switch result {
        case .notStarted, .loading:
            isLoading = false
        case .success:
            NotificationCenter.default.post(name: .favoriteConversationChanged,
                                            object: nil,
                                            userInfo: [conversationId: isFavorite])
            isLoading = false
        case .failure(let error):
            isLoading = false
            if let apiClientError = error as? APIClientError {
                presentError(userFacingError: UserFacingError(error: apiClientError))
            } else {
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            }
        }
    }

    func setIsConversationMuted(conversationId: Int64, isMuted: Bool) async {
        isLoading = true
        let result = await messagesService.updateIsConversationMuted(for: courseId, and: conversationId, isMuted: isMuted)
        switch result {
        case .notStarted, .loading:
            isLoading = false
        case .success:
            await loadConversations()
            isLoading = false
        case .failure(let error):
            isLoading = false
            if let error = error as? APIClientError {
                presentError(userFacingError: UserFacingError(error: error))
            } else {
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            }
        }
    }

    func setConversationIsHidden(conversationId: Int64, isHidden: Bool) async {
        isLoading = true
        let result = await messagesService.updateIsConversationHidden(for: courseId, and: conversationId, isHidden: isHidden)
        switch result {
        case .notStarted, .loading:
            isLoading = false
        case .success:
            await loadConversations()
            isLoading = false
        case .failure(let error):
            isLoading = false
            if let apiClientError = error as? APIClientError {
                presentError(userFacingError: UserFacingError(error: apiClientError))
            } else {
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            }
        }
    }

    /// Whether a conversation has unread messages, that is whether marking all conversations as read changes anything.
    var hasUnreadConversations: Bool {
        allConversations.value?.contains { ($0.baseConversation.unreadMessagesCount ?? 0) > 0 } ?? false
    }

    /// Marks every conversation of the course as read and shows what the server says afterwards, so that the unread
    /// counts never differ from it. Does nothing while another request runs, so that a double tap sends one request.
    func markAllConversationsAsRead() async {
        guard hasUnreadConversations, !isLoading else {
            return
        }
        isLoading = true
        let result = await messagesService.markAllConversationsAsRead(for: courseId)
        switch result {
        case .notStarted, .loading:
            break
        case .success:
            await loadConversations()
        case .failure(let error):
            if let apiClientError = error as? APIClientError {
                presentError(userFacingError: UserFacingError(error: apiClientError))
            } else {
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            }
        }
        isLoading = false
    }
}

// MARK: Functions to handle new conversation received socket

extension MessagesAvailableViewModel {
    private func onConversationMembershipMessageReceived(conversationWebsocketDTO: ConversationWebsocketDTO) {
        switch conversationWebsocketDTO.action {
        case .create, .update:
            handleUpdateOrCreate(updatedOrNewConversation: conversationWebsocketDTO.conversation)
        case .delete:
            handleDelete(deletedConversation: conversationWebsocketDTO.conversation)
        case .newMessage:
            handleNewMessage(conversationWithNewMessage: conversationWebsocketDTO.conversation)
        }
    }

    func onNewSocketMessageReceived(messageWebsocketDTO: MessageWebsocketDTO) {
        if case .create = messageWebsocketDTO.action,
           let conversation = messageWebsocketDTO.post.conversation {
            // The server sends a new message to its author as well, but does not count it as unread for them.
            let ownId = currentUserId()
            let isOwn = ownId != nil && messageWebsocketDTO.post.author?.id == ownId
            handleNewMessage(conversationWithNewMessage: conversation, isOwn: isOwn)
        }
    }

    private func handleUpdateOrCreate(updatedOrNewConversation: Conversation) {
        guard var conversations = allConversations.value else {
            // conversations not loaded yet
            return
        }
        if let conversationIndex = conversations.firstIndex(where: { $0.id == updatedOrNewConversation.id }) {
            // conversation is already cached -> update it
            conversations[conversationIndex] = updatedOrNewConversation
        } else {
            // conversation is not yet cached -> add it
            conversations.append(updatedOrNewConversation)
        }

        allConversations = .done(response: conversations)
    }

    private func handleDelete(deletedConversation: Conversation) {
        guard var conversations = allConversations.value else {
            // conversations not loaded yet
            return
        }
        conversations.removeAll(where: { $0.id == deletedConversation.id })
        allConversations = .done(response: conversations)
    }

    /// Counts a new message as unread unless the conversation is muted: the server does not count messages for muted
    /// participants, so a count here would disagree with the next reload. A message in the conversation the user is
    /// reading is not unread at all, and the server is told so. Neither is a message of the user (`isOwn`), which only
    /// moves its conversation up.
    func handleNewMessage(conversationWithNewMessage: Conversation, isOwn: Bool = false) {
        guard var conversations = allConversations.value else {
            // conversations not loaded yet
            return
        }
        guard let conversationIndex = conversations.firstIndex(where: { $0.id == conversationWithNewMessage.id }) else {
            return
        }

        var conversation = conversations[conversationIndex].baseConversation

        conversation.lastMessageDate = conversationWithNewMessage.baseConversation.lastMessageDate
        if !(conversation.isMuted ?? false) && !isOwn {
            if isReading(conversation.id) {
                // Numbered now, so that a message arriving unseen before the task runs replaces this read.
                let request = nextReadRequest(for: conversation.id)
                let conversationId = conversation.id
                Task { [weak self] in
                    await self?.markAsRead(conversationId: conversationId, request: request)
                }
            } else {
                conversation.unreadMessagesCount = (conversation.unreadMessagesCount ?? 0) + 1
                nextReadRequest(for: conversation.id)
            }
        }

        guard let updatedConversation = Conversation(conversation: conversation) else {
            log.error("Error adding new message to conversation")
            return
        }

        conversations[conversationIndex] = updatedConversation

        allConversations = .done(response: conversations)
    }

    /// Shows the conversations that the user read, on this device or another one, as read and removes their
    /// notifications. Ids that are not in the list change no count; their notifications go anyway, because the server
    /// says that they were read, also while the list is still loading. A read of this device that is still running lapses,
    /// so that its answer cannot bring back a count from before this read.
    func onConversationsRead(_ conversationReadDTO: ConversationReadDTO) async {
        let conversationIds = Set(conversationReadDTO.conversationIds)
        conversationIds.forEach { nextReadRequest(for: $0) }
        if var conversations = allConversations.value {
            for index in conversations.indices where conversationIds.contains(conversations[index].id) {
                var conversation = conversations[index].baseConversation
                conversation.unreadMessagesCount = 0
                guard let readConversation = Conversation(conversation: conversation) else {
                    log.error("Error marking a conversation as read")
                    continue
                }
                conversations[index] = readConversation
            }
            allConversations = .done(response: conversations)
        }
        await NotificationBadge(notifications: notifications).remove(ofConversations: conversationIds)
    }
}

// MARK: Reload Notification

extension Foundation.Notification.Name {
    // Sending a notification of this type causes the Notification List to be reloaded,
    // when favorites are changed from elsewhere.
    static let favoriteConversationChanged = Foundation.Notification.Name("FavoriteConversationChanged")
}
