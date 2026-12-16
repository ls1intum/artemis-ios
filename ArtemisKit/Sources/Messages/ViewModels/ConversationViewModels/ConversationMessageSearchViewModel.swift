import Common
import SharedModels
import SwiftUI

/// Searches the messages of one conversation.
@MainActor
@Observable
final class ConversationMessageSearchViewModel {
    enum State: Equatable {
        /// There is no search text yet.
        case idle
        case loading
        case results([Message])
        case failed
    }

    let course: CourseForOverviewDTO
    let conversation: Conversation

    private(set) var state = State.idle

    /// Search text to be used/modified by the view. The messages are searched when it has not changed for the debounce time.
    var searchText = "" {
        didSet {
            scheduleSearch()
        }
    }

    @ObservationIgnored private(set) var searchTask: Task<Void, Never>?

    private let messagesService: MessagesService
    private let debounce: @Sendable () async throws -> Void

    /// - Parameter debounce: Returns when the search text has been stable long enough, and throws when the task was cancelled.
    init(course: CourseForOverviewDTO,
         conversation: Conversation,
         messagesService: MessagesService = MessagesServiceFactory.shared,
         debounce: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .milliseconds(400)) }) {
        self.course = course
        self.conversation = conversation
        self.messagesService = messagesService
        self.debounce = debounce
    }

    deinit {
        searchTask?.cancel()
    }

    /// Searches the current text again, for example after a failed search.
    func retry() {
        scheduleSearch()
    }
}

private extension ConversationMessageSearchViewModel {
    /// Replaces the pending search by one for the current text.
    func scheduleSearch() {
        searchTask?.cancel()
        let searchTerm = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !searchTerm.isEmpty else {
            searchTask = nil
            state = .idle
            return
        }
        state = .loading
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
        let result = await messagesService.searchMessages(for: course.id,
                                                          channelIds: [conversation.id],
                                                          searchTerm: searchTerm)
        // A newer search text replaced this search while it was loading. The newer one owns the state.
        guard !Task.isCancelled else {
            return
        }
        switch result {
        case let .done(response: matches):
            state = .results(matches)
        default:
            state = .failed
        }
    }
}
