//
//  File.swift
//  
//
//  Created by Sven Andabaka on 23.04.23.
//

import Foundation
import Common
import UserStore
import SharedModels
import SwiftUI
import APIClient
import Navigation
import Observation

@MainActor
@Observable
class ConversationInfoSheetViewModel: BaseViewModel {
    let course: CourseForOverviewDTO

    private let _conversation: Binding<Conversation>
    var conversation: Conversation {
        get {
            _conversation.wrappedValue
        }
        set {
            _conversation.wrappedValue = newValue
        }
    }

    var isAddMemberSheetPresented = false
    var members: DataState<[ConversationUser]> = .loading
    var page = 0

    private let messagesService: MessagesService

    init(course: CourseForOverviewDTO, conversation: Binding<Conversation>, messagesService: MessagesService = MessagesServiceFactory.shared) {
        self.course = course
        self._conversation = conversation
        self.messagesService = messagesService
    }
}

extension ConversationInfoSheetViewModel {
    var canLeaveConversation: Bool {
        // not possible to leave a conversation as not a member
        if !(conversation.baseConversation.isMember ?? false) {
            return false
        }
        // the creator of a channel can not leave it
        if conversation.baseConversation is Channel && conversation.baseConversation.isCreator ?? false {
            return false
        }
        // can not leave a oneToOne chat
        if conversation.baseConversation is OneToOneChat {
            return false
        }
        // cannot leave course wide channel
        if (conversation.baseConversation as? Channel)?.isCourseWide ?? false {
            return false
        }
        return true
    }

    var canAddUsers: Bool {
        switch conversation {
        case .channel(let conversation):
            if conversation.isCourseWide ?? false {
                return false
            }
            switch conversation.subType ?? .general {
            case .general:
                return conversation.hasChannelModerationRights ?? false
            case .exercise, .lecture, .exam:
                return false
            }
        case .groupChat(let conversation):
            return conversation.isMember ?? false
        case .oneToOneChat:
            return false
        case .unknown:
            return false
        }
    }

    var canRemoveUsers: Bool {
        canAddUsers
    }

    /// Those with moderation rights in a channel, the moderators and course instructors, change the role of its members.
    private var hasModerationRights: Bool {
        (conversation.baseConversation as? Channel)?.hasChannelModerationRights ?? false
    }

    func canGrantModeratorRole(to member: ConversationUser) -> Bool {
        hasModerationRights && member.login != nil && member.isChannelModerator != true
    }

    /// The creator of a channel keeps the role, as in the web client.
    func canRevokeModeratorRole(from member: ConversationUser) -> Bool {
        hasModerationRights
            && member.login != nil
            && member.isChannelModerator == true
            && member.id != conversation.baseConversation.creator?.id
    }

    var canDeleteChannel: Bool {
        guard let channel = conversation.baseConversation as? Channel else { return false }
        let isTutorialGroupChannel = channel.tutorialGroupId != nil || channel.tutorialGroupTitle != nil
        let hasChannelModerationRights = channel.hasChannelModerationRights ?? false
        let isChannelModerator = channel.isChannelModerator ?? false
        let isCreator = channel.isCreator ?? false

        return !isTutorialGroupChannel && hasChannelModerationRights && isChannelModerator && isCreator
    }
}

extension ConversationInfoSheetViewModel {
    func refreshConversation() async {
        // MessagesService exposes the conversation list, so resolve this conversation from it.
        let result = await messagesService.getConversations(for: course.id)

        let state: DataState<Conversation> = result.flatMap { conversations in
            guard let conversation = conversations.first(where: { $0.id == conversation.id }) else {
                return .failure(UserFacingError(title: R.string.localizable.conversationNotLoaded()))
            }
            return .success(conversation)
        }

        switch state {
        case .loading:
            break
        case let .failure(error):
            presentError(userFacingError: error)
        case let .done(response):
            conversation = response
        }
    }

    func loadMembers() async {
        members = await messagesService.getMembersOfConversation(for: course.id, conversationId: conversation.id, page: page)
    }

    func loadNextMemberPage() async {
        page += 1
        await loadMembers()
    }

    func loadPreviousMemberPage() async {
        page -= 1
        await loadMembers()
    }

    func removeMemberFromConversation(member: ConversationUser) async {
        guard let username = member.login else {
            presentError(userFacingError: UserFacingError(title: R.string.localizable.cantRemoveMembers()))
            return
        }

        let result: NetworkResponse
        switch conversation {
        case .channel(let conversation):
            result = await messagesService.removeMembersFromChannel(for: course.id, channelId: conversation.id, usernames: [username])
        case .groupChat(let conversation):
            result = await messagesService.removeMembersFromGroupChat(for: course.id, groupChatId: conversation.id, usernames: [username])
        case .oneToOneChat, .unknown:
            result = .failure(error: UserFacingError(title: R.string.localizable.conversationNotLoaded()))
        }

        switch result {
        case .notStarted, .loading:
            break
        case .success:
            await loadMembers()
            await refreshConversation()
        case .failure(let error):
            presentError(userFacingError: UserFacingError(title: error.localizedDescription))
        }
    }

    /// Makes the member a moderator of the channel or takes the role away. The role of a member can change the rights
    /// of the user themselves, so the conversation is loaded again together with the members.
    func setModeratorRole(_ isModerator: Bool, for member: ConversationUser) async {
        guard let username = member.login, case .channel(let channel) = conversation else {
            presentError(userFacingError: UserFacingError(title: R.string.localizable.cantChangeModeratorRole()))
            return
        }

        isLoading = true
        defer {
            isLoading = false
        }

        let result: NetworkResponse
        if isModerator {
            result = await messagesService.grantChannelModeratorRole(for: course.id, channelId: channel.id, usernames: [username])
        } else {
            result = await messagesService.revokeChannelModeratorRole(for: course.id, channelId: channel.id, usernames: [username])
        }

        switch result {
        case .notStarted, .loading:
            break
        case .success:
            await loadMembers()
            await refreshConversation()
        case .failure(let error):
            presentError(userFacingError: UserFacingError(title: error.localizedDescription))
        }
    }

    func leaveConversation() async -> Bool {
        let result: NetworkResponse
        switch conversation {
        case .channel(let conversation):
            result = await messagesService.leaveChannel(for: course.id, channelId: conversation.id)
        case .groupChat(let conversation):
            result = await messagesService.leaveConversation(for: course.id, groupChatId: conversation.id)
        case .oneToOneChat, .unknown:
            // do nothing
            return false
        }

        switch result {
        case .notStarted, .loading:
            return false
        case .success:
            return true
        case .failure(let error):
            presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            return false
        }
    }

    func archiveChannel() async {
        let result = await messagesService.archiveChannel(for: course.id, channelId: conversation.id)

        switch result {
        case .notStarted, .loading:
            break
        case .success:
            await refreshConversation()
        case .failure(let error):
            presentError(userFacingError: UserFacingError(title: error.localizedDescription))
        }
    }

    func unarchiveChannel() async {
        let result = await messagesService.unarchiveChannel(for: course.id, channelId: conversation.id)

        switch result {
        case .notStarted, .loading:
            break
        case .success:
            await refreshConversation()
        case .failure(let error):
            presentError(userFacingError: UserFacingError(title: error.localizedDescription))
        }
    }

    func editName(newName: String) async {
        let result = await messagesService.editConversation(for: course.id, conversation: conversation, newName: newName)
        isLoading = false

        switch result {
        case .loading:
            break
        case .failure(let error):
            presentError(userFacingError: error)
        case .done(let response):
            conversation = response
        }
    }

    func editTopic(newTopic: String) async {
        let result = await messagesService.editConversation(for: course.id, conversation: conversation, newTopic: newTopic)
        isLoading = false

        switch result {
        case .loading:
            break
        case .failure(let error):
            presentError(userFacingError: error)
        case .done(let response):
            conversation = response
        }
    }

    func editDescription(newDescription: String) async {
        let result = await messagesService.editConversation(for: course.id, conversation: conversation, newDescription: newDescription)
        isLoading = false

        switch result {
        case .loading:
            break
        case .failure(let error):
            presentError(userFacingError: error)
        case .done(let response):
            conversation = response
        }
    }

    func setIsConversationFavorite(isFavorite: Bool) async {
        isLoading = true
        let result = await messagesService.updateIsConversationFavorite(for: course.id, and: conversation.id, isFavorite: isFavorite)
        isLoading = false
        switch result {
        case .notStarted, .loading:
            break
        case .success:
            toggleChannelIsFavorite()
        case .failure(let error):
            if let apiClientError = error as? APIClientError {
                presentError(userFacingError: UserFacingError(error: apiClientError))
            } else {
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            }
        }
    }

    private func toggleChannelIsFavorite() {
        if var convo = conversation.baseConversation as? Channel {
            convo.isFavorite?.toggle()
            conversation = .channel(conversation: convo)
        } else if var convo = conversation.baseConversation as? GroupChat {
            convo.isFavorite?.toggle()
            conversation = .groupChat(conversation: convo)
        } else if var convo = conversation.baseConversation as? OneToOneChat {
            convo.isFavorite?.toggle()
            conversation = .oneToOneChat(conversation: convo)
        }
        NotificationCenter.default.post(name: .favoriteConversationChanged,
                                        object: nil,
                                        userInfo: [
                                            conversation.id: conversation.baseConversation.isFavorite as Any
                                        ])
    }

    func sendMessageToUser(with login: String, navigationController: NavigationController, completion: @escaping () -> Void) {
        isLoading = true
        Task {
            let messageCellModel = MessageCellModel(course: course, conversationPath: nil, isHeaderVisible: false, roundBottomCorners: false, retryButtonAction: {})
            if let conversation = await messageCellModel.getOneToOneChatOrCreate(login: login) {
                navigationController.goToCourseConversation(courseId: course.id, conversation: conversation)
                completion()
            }
            isLoading = false
        }
    }

    func deleteChannel() async -> Bool {
        let result = await messagesService.deleteChannel(for: course.id, channelId: conversation.id)

        switch result {
        case .notStarted, .loading:
            return false
        case .success:
            return true
        case .failure(let error):
            presentError(userFacingError: UserFacingError(title: error.localizedDescription))
            return false
        }
    }

    func toggleChannelPrivacy() async {
        let result = await messagesService.toggleChannelPrivacy(for: course.id, channelId: conversation.id)

        switch result {
        case .success:
            await refreshConversation()
        case .failure(let error):
            presentError(userFacingError: UserFacingError(title: error.localizedDescription))
        default: break
        }
    }
}
