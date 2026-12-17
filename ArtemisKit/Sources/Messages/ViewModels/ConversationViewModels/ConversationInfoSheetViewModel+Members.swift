//
//  ConversationInfoSheetViewModel+Members.swift
//  ArtemisKit
//

import APIClient
import Common
import Foundation
import RswiftResources
import SharedModels

/// The member list of the info sheet: who may change which role, the search and the pages, and the changes to the members.
extension ConversationInfoSheetViewModel {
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

    /// The text that is sent to the server: the members whose name or login contain it, all of them when it is blank.
    private var memberQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearchingMembers: Bool {
        !memberQuery.isEmpty
    }

    /// With a search the number of members of the channel says nothing about the number of matches, and the server answers
    /// without a total. A full page may be followed by another one, a shorter page ends the list.
    var hasNextMemberPage: Bool {
        if isSearchingMembers {
            guard case .done(let found) = members else {
                return false
            }
            return found.count >= ConversationMembersPaging.pageSize
        }
        return (conversation.baseConversation.numberOfMembers ?? 0) > (page + 1) * ConversationMembersPaging.pageSize
    }

    var showsMemberPageControls: Bool {
        page > 0 || hasNextMemberPage
    }

    /// Returns whether the answer is shown, which it is not when a later request replaced this one.
    @discardableResult
    func loadMembers() async -> Bool {
        let query = memberQuery
        let requestedPage = page
        membersRequest += 1
        let request = membersRequest
        let answer = await messagesService.getMembersOfConversation(for: course.id, conversationId: conversation.id,
                                                                    searchText: query, page: requestedPage)
        // The user typed on or turned the page while the server answered, or the members were asked for again after a
        // change: this answer belongs to an earlier question.
        guard request == membersRequest, query == memberQuery, requestedPage == page else {
            return false
        }
        members = answer
        return true
    }

    /// Loads the shown page again after the server announced a change of the conversation, such as a new role or a
    /// member who joined or left. Members who left can empty the last pages, which then give way to the last page with
    /// members. A later request ends this one, so that it turns no page.
    func reloadMembers() async {
        while await loadMembers(), case .done(let found) = members, found.isEmpty, page > 0 {
            page -= 1
        }
    }

    /// Searches from the first page, as the pages of an earlier text do not exist for the new one.
    func searchMembers() async {
        page = 0
        await loadMembers()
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
}
