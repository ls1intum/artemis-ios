//
//  QueuedMessageTransport.swift
//  ArtemisKit
//

import APIClient
import Foundation
import SharedModels
import UserStore

/// How one attempt to send a queued message ended.
struct QueuedMessageAttempt: Sendable {
    let result: QueuedMessageSendResult
    /// The created message, which an open conversation shows at once. `nil` for a reply.
    var message: Message?
}

/// Sends queued messages. A protocol, so that tests see the attempts instead of the server.
@MainActor
protocol QueuedMessageTransport {
    /// Starts one attempt to send the stored request `body` with the credentials of the login session `sessionID`.
    func send(_ body: Data, to route: QueuedMessageRoute, sessionID: UUID) -> Task<QueuedMessageAttempt, Never>
}

/// Sends with `APIClient`. A background `URLSession` would continue while the app is suspended, but it repeats an
/// upload on its own after the connection was lost, also if the server has already created the message (NET-9).
struct APIClientQueuedMessageTransport: QueuedMessageTransport {
    private let client = APIClient()

    func send(_ body: Data, to route: QueuedMessageRoute, sessionID: UUID) -> Task<QueuedMessageAttempt, Never> {
        Task {
            await UserSession.withRequiredSession(sessionID) {
                await attempt(body, to: route)
            }
        }
    }

    func attempt(_ body: Data, to route: QueuedMessageRoute) async -> QueuedMessageAttempt {
        do {
            switch route.kind {
            case .message:
                return await sendMessage(try JSONDecoder().decode(MessagesServiceImpl.SendMessageRequest.self, from: body))
            case .reply:
                return await sendReply(try JSONDecoder().decode(MessagesServiceImpl.SendAnswerMessageRequest.self, from: body))
            }
        } catch {
            // The stored request cannot be read, which no further attempt changes.
            return QueuedMessageAttempt(result: .notSent(isFinal: true))
        }
    }

    private func sendMessage(_ request: MessagesServiceImpl.SendMessageRequest) async -> QueuedMessageAttempt {
        switch await client.sendRequest(request) {
        case let .success((message, _)):
            QueuedMessageAttempt(result: .sent, message: message)
        case let .failure(error):
            QueuedMessageAttempt(result: QueuedMessageSendResult(error))
        }
    }

    private func sendReply(_ request: MessagesServiceImpl.SendAnswerMessageRequest) async -> QueuedMessageAttempt {
        switch await client.sendRequest(request) {
        case let .success((response, _)):
            // An answer that is not the created reply leaves open whether the server created it.
            let isCreated = (try? JSONDecoder().decode(CreatedReply.self, from: Data(response.rawData.utf8))) != nil
            return QueuedMessageAttempt(result: isCreated ? .sent : .uncertain)
        case let .failure(error):
            return QueuedMessageAttempt(result: QueuedMessageSendResult(error))
        }
    }

    /// The part of the created reply that proves that the server created it.
    private struct CreatedReply: Decodable {
        let id: Int64
    }
}
