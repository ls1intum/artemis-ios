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

    /// How a reconcile of the loaded messages ended.
    enum ReconcileOutcome {
        /// The loaded messages were replaced with the server's current state.
        case updated
        /// A request failed, so the loaded messages stayed as they were.
        case failed
        /// A filter change replaced the messages meanwhile, or the task was cancelled, so the result was dropped.
        case superseded
    }

    /// Reconciles the loaded messages after every new STOMP session reported by `events`, until the stream ends.
    func listen(toConnectionEvents events: AsyncStream<ArtemisStompConnectionEvent>) {
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            for await event in events where event == .connected {
                guard let self else {
                    return
                }
                requestReconcile()
            }
        }
    }

    /// Reloads the messages again after the reload after a reconnect failed. Does nothing while a retry runs.
    func retryReconcile() {
        guard dataStatus == .outdated else {
            return
        }
        dataStatus = .updating
        requestReconcile()
    }

    /// Runs a reconcile, or one more after the running one if a reconcile is running.
    ///
    /// Only one reconcile runs at a time, because each one collects the websocket messages that arrive while it loads,
    /// and a second one would reset that collection. Any number of requests during a run cause exactly one more run.
    /// `dataStatus` follows the last run only, so an earlier run neither ends a retry's progress nor reports its result.
    func requestReconcile() {
        isReconcileRequested = true
        guard reconcileTask == nil else {
            return
        }
        reconcileTask = Task { [weak self] in
            while let self, isReconcileRequested, !Task.isCancelled {
                isReconcileRequested = false
                let outcome = await reconcileLoadedMessages()
                if !isReconcileRequested, !Task.isCancelled {
                    publish(outcome)
                }
            }
            self?.reconcileTask = nil
        }
    }

    /// Replaces the loaded messages with the server's current state of the same pages.
    ///
    /// Deletions and edits sent while the websocket was down never arrive, and `loadMessages` only adds, so the loaded
    /// pages are fetched again and replace the set. Websocket messages that arrive meanwhile are applied again afterwards,
    /// because the responses can predate them. Loads that are still running when the messages are replaced are dropped.
    /// If a request fails, the loaded messages stay, and `requestReconcile` shows them as outdated with a retry.
    @discardableResult
    func reconcileLoadedMessages() async -> ReconcileOutcome {
        missedEventsDuringReconcile = []
        defer {
            missedEventsDuringReconcile = nil
        }
        loadGeneration += 1
        let loaded: (messages: [Message], page: Int, highestPage: Int)
        switch await fetchLoadedPages() {
        case let .loaded(messages, page, highestPage):
            loaded = (messages, page, highestPage)
        case .failed:
            return .failed
        case .superseded:
            return .superseded
        }
        // Loads that started while the pages were fetched predate the replacement, too.
        loadGeneration += 1
        let generation = loadGeneration
        let selectedFilter = filter.selectedFilter
        // Assigning would not notify observers when only the content of messages changed, because
        // `IdentifiableMessage` compares IDs only. Replacing the elements in place always notifies them.
        messages.replaceElements(with: Set(loaded.messages.map(IdentifiableMessage.init)))
        page = loaded.page
        highestLoadedPage = loaded.highestPage
        diff = 0
        // The pages can contain messages that arrived while the websocket was down.
        wasReadOnOpening = true
        markAsRead()
        let missedEvents = missedEventsDuringReconcile ?? []
        missedEventsDuringReconcile = nil
        // The replayed messages load their forwarded previews with the single silent request below.
        replay(missedEvents)
        await loadForwardedMessages(silently: true)
        // A filter change while the previews loaded replaced these messages, and its own load decides the status.
        guard generation == loadGeneration, filter.selectedFilter == selectedFilter, !Task.isCancelled else {
            return .superseded
        }
        return .updated
    }
}

private extension ConversationViewModel {

    /// The result of fetching the loaded pages again.
    enum LoadedPages {
        /// The messages of pages `0...highestLoadedPage`, the page to continue from and the highest page fetched.
        case loaded(messages: [Message], page: Int, highestPage: Int)
        /// A request failed.
        case failed
        /// The messages were replaced meanwhile, for example by a filter change, or the task was cancelled.
        case superseded
    }

    func fetchLoadedPages() async -> LoadedPages {
        let loadedPages = highestLoadedPage
        let generation = loadGeneration
        let selectedFilter = filter.selectedFilter
        var fetched: [Message] = []
        for index in 0...loadedPages {
            let result = await messagesService.getMessages(for: course.id, and: conversation.id, filter: filter, page: index)
            // The filter is a class, so changing it in place does not run the observer of `filter`, which increases
            // the generation. Either way, this response belongs to the previous filter.
            guard generation == loadGeneration, filter.selectedFilter == selectedFilter, !Task.isCancelled else {
                return .superseded
            }
            switch result {
            case .loading:
                return .failed
            case let .failure(error: error):
                log.error(error)
                return .failed
            case let .done(response: response):
                fetched += response
                // Same rule as `loadMessages`: a short page is the end of the history.
                if response.count < MessagesServiceImpl.GetMessagesRequest.size {
                    return .loaded(messages: fetched, page: max(index - 1, 0), highestPage: index)
                }
            }
        }
        return .loaded(messages: fetched, page: loadedPages, highestPage: loadedPages)
    }

    /// Shows the outcome of the last reconcile of a burst.
    func publish(_ outcome: ReconcileOutcome) {
        switch outcome {
        case .updated:
            dataStatus = .upToDate
        case .failed:
            dataStatus = .outdated
        case .superseded:
            // A retry that a filter change overtook must not keep its progress; the filter's load sets the status
            // when it replaces the messages.
            if dataStatus == .updating {
                dataStatus = .outdated
            }
        }
    }
}

private extension Set where Element == IdentifiableMessage {

    /// Replaces all elements with `elements` in a single in-place mutation.
    mutating func replaceElements(with elements: Self) {
        self = elements
    }
}
