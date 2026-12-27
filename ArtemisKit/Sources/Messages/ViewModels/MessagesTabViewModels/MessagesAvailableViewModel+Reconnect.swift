//
//  MessagesAvailableViewModel+Reconnect.swift
//  ArtemisKit
//

import APIClient
import Common
import SwiftyBeaver

extension MessagesAvailableViewModel {

    /// Refreshes the conversations after every reconnect reported by `events`, until the stream ends, because
    /// messages and membership changes sent while the websocket was down never arrive.
    func listen(toConnectionEvents events: AsyncStream<ArtemisStompConnectionEvent>) {
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            for await _ in StompReconnects(events: events) {
                guard let self else {
                    return
                }
                await refreshConversationsSilently()
            }
        }
    }

    /// Loads the conversations again while the list stays visible, without a spinner or an error.
    ///
    /// A failure keeps the shown conversations, because they are more useful than an error for a refresh the user did not
    /// ask for. Does nothing while the first load runs, which brings the current state anyway, and drops the result
    /// if a newer load started meanwhile, as `loadConversations()` does.
    func refreshConversationsSilently() async {
        if case .loading = allConversations {
            return
        }
        conversationLoads += 1
        let load = conversationLoads
        let result = await messagesService.getConversations(for: courseId)
        guard load == conversationLoads else {
            return
        }
        switch result {
        case .loading:
            break
        case .failure(let error):
            log.error(error)
        case .done:
            allConversations = result
        }
    }
}
