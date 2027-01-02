//
//  ConversationViewModel+Load.swift
//  ArtemisKit
//

import Common
import SharedModels
import SwiftyBeaver

extension ConversationViewModel {

    func loadEarlierMessages() async {
        guard missedEventsDuringReconcile == nil else { return }
        // Loading history must not replay the scroll requested by a previous incoming message.
        shouldScrollToId = nil
        let (quotient, _) = diff.quotientAndRemainder(dividingBy: MessagesServiceImpl.GetMessagesRequest.size)
        await loadMessages(page: page + 1 + quotient)
    }

    /// Loads `requestedPage`, or the current page if `nil`. The page cursor only moves when the response is applied.
    func loadMessages(keepingOldMessages: Bool = true, page requestedPage: Int? = nil) async {
        defer {
            isLoadingMessages = false
        }

        let requestedPage = requestedPage ?? page
        let generation = loadGeneration
        let result = await messagesService.getMessages(for: course.id, and: conversation.id, filter: filter, page: requestedPage)
        // A reconcile or a filter change replaced the messages meanwhile, and this response predates it.
        guard generation == loadGeneration else {
            return
        }
        switch result {
        case .loading:
            break
        case let .done(response: response):
            if !wasReadOnOpening {
                wasReadOnOpening = true
                markAsRead()
            }
            highestLoadedPage = max(highestLoadedPage, requestedPage)
            // Keep existing members in new, i.e., update existing members in messages.
            messages = Set(response.map(IdentifiableMessage.init))
                .union(keepingOldMessages ? messages : [])
            page = requestedPage
            if page > 0, response.count < MessagesServiceImpl.GetMessagesRequest.size {
                page -= 1
            }
            diff = 0
            if !keepingOldMessages {
                // The whole set is then the server's current state, also if a reload after a reconnect had failed.
                dataStatus = .upToDate
            }
            await loadForwardedMessages()
        case let .failure(error: error):
            presentError(userFacingError: error)
        }
    }

    /// Loads the previews of forwarded messages that are missing. If `silently`, a failure is only logged and the loaded previews stay.
    func loadForwardedMessages(forceIds: [Int64] = [], silently: Bool = false) async {
        let messagesWithForwarded = messages.filter { $0.rawValue.hasForwardedMessages ?? false }
        let loadedIds = Set(forwardedSourcePosts.map(\.id))
        let missingIds = messagesWithForwarded.map(\.id).filter { !loadedIds.contains($0) } + forceIds
        if !missingIds.isEmpty {
            let result = await messagesService.getForwardedMessages(for: missingIds, courseId: course.id)
            switch result {
            case .loading:
                break
            case .failure(let error) where silently:
                log.error(error)
            case .failure(let error):
                presentError(userFacingError: error)
            case .done(let response):
                forwardedSourcePosts += response
            }
        }
    }
}
