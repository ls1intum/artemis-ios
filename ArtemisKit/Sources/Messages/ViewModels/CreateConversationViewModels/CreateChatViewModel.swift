//
//  CreateChatViewModel.swift
//  
//
//  Created by Sven Andabaka on 23.04.23.
//

import Foundation
import Common
import SharedModels
import Observation

@MainActor
@Observable
class CreateChatViewModel: BaseViewModel {

    var searchText = "" {
        didSet {
            startSearch()
        }
    }
    /// The roles that the search is limited to.
    private(set) var searchedRoles = Set(UserSearchRole.allCases)
    var searchResults: DataState<[ConversationUser]> = .done(response: [])

    var selectedUsers: [ConversationUser] = []

    /// Identifies the newest search. The answers arrive in any order, and only the one to the newest search is shown.
    @ObservationIgnored private var searchID = UUID()

    let courseId: Int
    private let messagesService: MessagesService

    init(courseId: Int, messagesService: MessagesService = MessagesServiceFactory.shared) {
        self.courseId = courseId
        self.messagesService = messagesService
    }

    func loadUsers() async {
        let id = UUID()
        searchID = id
        await loadUsers(for: id)
    }

    private func loadUsers(for id: UUID) async {
        guard searchID == id else { return }
        let results = await messagesService.searchForUsers(for: courseId, searchText: searchText, roles: searchedRoles)
        guard searchID == id else { return }
        searchResults = results
    }

    private func startSearch() {
        // This already ends a running search, also when the text is too short for a new one.
        let id = UUID()
        searchID = id
        guard searchText.count > 2 else {
            searchResults = .done(response: [])
            return
        }
        searchResults = .loading
        Task {
            await loadUsers(for: id)
        }
    }

    func setSearch(for role: UserSearchRole, isIncluded: Bool) {
        if isIncluded {
            searchedRoles.insert(role)
        } else if searchedRoles.count > 1 {
            // A search without any role would never find someone.
            searchedRoles.remove(role)
        }
        startSearch()
    }

    func stage(user: ConversationUser) {
        if !selectedUsers.contains(user) {
            selectedUsers.append(user)
        }
    }

    func unstage(user: ConversationUser) {
        selectedUsers.removeAll(where: { $0.id == user.id })
    }

    func createChat() async -> Int64? {
        let usernames = selectedUsers.compactMap { $0.login }

        if usernames.isEmpty {
            presentError(userFacingError: UserFacingError(title: String(localized: .selectAtLeastOneUser)))
            return nil
        }

        if usernames.count > 1 {
            let result = await messagesService.createGroupChat(for: courseId, usernames: usernames)
            switch result {
            case .loading:
                return nil
            case .failure(let error):
                presentError(userFacingError: error)
                return nil
            case .done(let response):
                return response.id
            }
        } else {
            let result = await messagesService.createOneToOneChat(for: courseId, username: usernames.first ?? "")
            switch result {
            case .loading:
                return nil
            case .failure(let error):
                presentError(userFacingError: error)
                return nil
            case .done(let response):
                return response.id
            }
        }
    }

    func addUsersToConversation(_ conversation: Conversation) async -> Bool {
        let usernames = selectedUsers.compactMap { $0.login }

        switch conversation {
        case .channel(let conversation):
            let result = await messagesService.addMembersToChannel(for: courseId, channelId: conversation.id, usernames: usernames)
            switch result {
            case .loading, .notStarted:
                return false
            case .failure(let error):
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
                return false
            case .success:
                return true
            }
        case .groupChat(let conversation):
            let result = await messagesService.addMembersToGroupChat(for: courseId, groupChatId: conversation.id, usernames: usernames)
            switch result {
            case .loading, .notStarted:
                return false
            case .failure(let error):
                presentError(userFacingError: UserFacingError(title: error.localizedDescription))
                return false
            case .success:
                return true
            }
        default:
            presentError(userFacingError: UserFacingError(title: String(localized: .cantAddUserToThisConversation)))
            return false
        }
    }
}
