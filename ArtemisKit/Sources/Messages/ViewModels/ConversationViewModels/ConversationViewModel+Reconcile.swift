//
//  ConversationViewModel+Reconcile.swift
//  ArtemisKit
//

import APIClient
import Common
import Foundation
import SharedModels
import SwiftyBeaver

extension ConversationViewModel {

    /// Reconciles the loaded messages after every new STOMP session reported by `events`, until the stream ends.
    func listen(toConnectionEvents events: AsyncStream<ArtemisStompConnectionEvent>) {
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            for await event in events where event == .connected {
                guard let self else {
                    return
                }
                await reconcileLoadedMessages()
            }
        }
    }

    /// Replaces the loaded messages with the server's current state of the same pages.
    ///
    /// Deletions and edits sent while the websocket was down never arrive, and `loadMessages` only adds, so the loaded
    /// pages are fetched again and replace the set. Websocket messages that arrive meanwhile are applied again afterwards,
    /// because the responses can predate them. Loads that are still running when the messages are replaced are dropped.
    /// If a request fails, the loaded messages stay, and the next reconnect tries again. Failures are logged, not shown.
    func reconcileLoadedMessages() async {
        missedEventsDuringReconcile = []
        defer {
            missedEventsDuringReconcile = nil
        }
        loadGeneration += 1
        guard let loaded = await fetchLoadedPages() else {
            return
        }
        // Loads that started while the pages were fetched predate the replacement, too.
        loadGeneration += 1
        // Assigning would not notify observers when only the content of messages changed, because
        // `IdentifiableMessage` compares IDs only. Replacing the elements in place always notifies them.
        messages.replaceElements(with: Set(loaded.messages.map(IdentifiableMessage.init)))
        page = loaded.page
        highestLoadedPage = loaded.highestPage
        diff = 0
        let missedEvents = missedEventsDuringReconcile ?? []
        missedEventsDuringReconcile = nil
        // The replayed messages load their forwarded previews with the single silent request below.
        replay(missedEvents)
        await loadForwardedMessages(silently: true)
    }
}

private extension ConversationViewModel {

    /// The messages of pages `0...highestLoadedPage`, the page to continue from and the highest page fetched,
    /// or `nil` if a request failed or the messages were replaced meanwhile, for example by a filter change.
    func fetchLoadedPages() async -> (messages: [Message], page: Int, highestPage: Int)? {
        let loadedPages = highestLoadedPage
        let generation = loadGeneration
        let selectedFilter = filter.selectedFilter
        var fetched: [Message] = []
        for index in 0...loadedPages {
            let result = await messagesService.getMessages(for: course.id, and: conversation.id, filter: filter, page: index)
            // The filter is a class, so changing it in place does not run the observer of `filter`, which increases
            // the generation. Either way, this response belongs to the previous filter.
            guard generation == loadGeneration, filter.selectedFilter == selectedFilter else {
                return nil
            }
            switch result {
            case .loading:
                return nil
            case let .failure(error: error):
                log.error(error)
                return nil
            case let .done(response: response):
                fetched += response
                // Same rule as `loadMessages`: a short page is the end of the history.
                if response.count < MessagesServiceImpl.GetMessagesRequest.size {
                    return (fetched, max(index - 1, 0), index)
                }
            }
        }
        return (fetched, loadedPages, loadedPages)
    }
}

private extension Set where Element == IdentifiableMessage {

    /// Replaces all elements with `elements` in a single in-place mutation.
    mutating func replaceElements(with elements: Self) {
        self = elements
    }
}
