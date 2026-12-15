//
//  ConversationSearchViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 11.11.25.
//

import Common
import SharedModels
import SwiftUI

@MainActor
@Observable
class ConversationSearchViewModel {
    let conversationListViewModel: ConversationListViewModel

    var isLoading = false
    var limitConversations = true
    var limitMessages = true

    /// Search text to be used/modified by the view. The messages are searched when it has not changed for the debounce time.
    var searchText = "" {
        didSet {
            scheduleSearch()
        }
    }

    var messages = [Message]()
    @ObservationIgnored private(set) var searchTask: Task<Void, Never>?

    private let messagesService: MessagesService
    private let debounce: @Sendable () async throws -> Void

    var noResults: Bool {
        conversations.isEmpty && !isLoading && messages.isEmpty
    }

    var conversations: ArraySlice<Conversation> {
        conversationListViewModel.conversations.filter {
            $0.baseConversation.conversationName.localizedStandardContains(searchText)
        }
        .prefix(limitConversations ? 5 : .max)
    }

    var limitedMessages: ArraySlice<Message> {
        messages.prefix(limitMessages ? 3 : .max)
    }

    /// - Parameter debounce: Returns when the search text has been stable long enough, and throws when the task was cancelled.
    init(conversationListViewModel: ConversationListViewModel,
         messagesService: MessagesService = MessagesServiceFactory.shared,
         debounce: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .milliseconds(400)) }) {
        self.conversationListViewModel = conversationListViewModel
        self.messagesService = messagesService
        self.debounce = debounce
    }

    deinit {
        searchTask?.cancel()
    }
}

private extension ConversationSearchViewModel {
    /// Replaces the pending search by one for the current text.
    func scheduleSearch() {
        searchTask?.cancel()
        let searchTerm = searchText
        guard !searchTerm.isEmpty else {
            searchTask = nil
            messages = []
            isLoading = false
            return
        }
        searchTask = Task { [weak self, debounce] in
            do {
                try await debounce()
            } catch {
                // Cancelled by a newer search text, which has its own task.
                return
            }
            await self?.loadMessages(matching: searchTerm)
        }
    }

    func loadMessages(matching searchTerm: String) async {
        isLoading = true
        let channelIds = conversationListViewModel.conversations.map { $0.id }
        let result = await messagesService.searchMessages(for: conversationListViewModel.parentViewModel.courseId,
                                                          channelIds: channelIds,
                                                          searchTerm: searchTerm)
        // A newer search text replaced this search while it was loading. The newer one owns the state.
        guard !Task.isCancelled else {
            return
        }
        isLoading = false
        switch result {
        case let .done(response: matches):
            messages = matches
        default:
            messages = []
        }
    }
}
