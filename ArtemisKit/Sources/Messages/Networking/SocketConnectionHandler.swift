//
//  SocketConnectionHandler.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 15.11.24.
//

import APIClient
import Foundation

/// Keeps one stomp subscription per topic for as long as anyone holds it.
///
/// Every view model that needs a topic holds a `SocketSubscription` for it. The topic is subscribed with the first holder
/// and ends with the last one, so leaving one screen never ends a topic that another screen still needs.
@MainActor
final class SocketConnectionHandler {
    typealias Subscribe = @MainActor (_ topic: String) -> AsyncStream<(any Sendable)?>

    private struct Entry {
        var holders: Int
        let task: Task<Void, Never>
    }

    private let subscribe: Subscribe
    private let messageBroadcast = SocketBroadcast<MessageWebsocketDTO>()
    private var membershipBroadcasts: [Int: SocketBroadcast<ConversationWebsocketDTO>] = [:]
    private let readBroadcast = SocketBroadcast<ConversationReadDTO>()
    private var entries: [String: Entry] = [:]

    static let shared = SocketConnectionHandler { ArtemisStompClient.shared.subscribe(to: $0) }

    init(subscribe: @escaping Subscribe) {
        self.subscribe = subscribe
    }

    isolated deinit {
        entries.values.forEach { $0.task.cancel() }
    }

    /// Messages of the channel and conversation topics. Every call returns a stream of its own.
    ///
    /// Messages of every course arrive here; listeners match them by the conversation id, which is unique across courses.
    func messages() -> AsyncStream<MessageWebsocketDTO> {
        messageBroadcast.stream()
    }

    /// Changes of the membership in conversations of the course. Every call returns a stream of its own.
    func conversations(courseId: Int) -> AsyncStream<ConversationWebsocketDTO> {
        membershipBroadcast(courseId: courseId).stream()
    }

    /// Conversations that the user read, on this device or another one. Every call returns a stream of its own.
    ///
    /// Reads of every course arrive here; listeners match them by the conversation id, which is unique across courses.
    func conversationsRead() -> AsyncStream<ConversationReadDTO> {
        readBroadcast.stream()
    }

    /// Changes of the websocket connection. Every call returns a stream of its own.
    func connectionEvents() -> AsyncStream<ArtemisStompConnectionEvent> {
        ArtemisStompClient.shared.connectionEvents()
    }

    /// The state of the websocket connection: the current one first, then every change. Every call returns a stream of its own.
    func connectionStates() -> AsyncStream<ArtemisStompConnectionState> {
        ArtemisStompClient.shared.connectionStates()
    }

    func subscribeToChannelNotifications(courseId: Int) -> SocketSubscription {
        hold(WebSocketTopic.makeChannelNotifications(courseId: courseId), deliver: messageDelivery())
    }

    func subscribeToConversationNotifications(userId: Int64) -> SocketSubscription {
        hold(WebSocketTopic.makeConversationNotifications(userId: userId), deliver: messageDelivery())
    }

    func subscribeToMembershipNotifications(courseId: Int, userId: Int64) -> SocketSubscription {
        let broadcast = membershipBroadcast(courseId: courseId)
        return hold(WebSocketTopic.makeConversationMembershipNotifications(courseId: courseId, userId: userId)) { message in
            if let conversationWebsocketDTO = JSONDecoder.getTypeFromSocketMessage(type: ConversationWebsocketDTO.self, message: message) {
                broadcast.send(conversationWebsocketDTO)
            }
        }
    }

    /// Servers that do not sync the read state never send on this topic, so subscribing to it is harmless there.
    func subscribeToReadNotifications(courseId: Int, userId: Int64) -> SocketSubscription {
        hold(WebSocketTopic.makeConversationReadNotifications(courseId: courseId, userId: userId)) { [readBroadcast] message in
            if let conversationReadDTO = JSONDecoder.getTypeFromSocketMessage(type: ConversationReadDTO.self, message: message) {
                readBroadcast.send(conversationReadDTO)
            }
        }
    }

    /// Ends the hold of one subscription, and the topic with the last one.
    func release(_ topic: String) {
        guard var entry = entries[topic] else {
            return
        }
        entry.holders -= 1
        if entry.holders > 0 {
            entries[topic] = entry
        } else {
            entries[topic] = nil
            // Ending the reading task ends its stream, and with it this one stomp subscription.
            entry.task.cancel()
        }
    }

    private func hold(_ topic: String, deliver: @escaping @MainActor ((any Sendable)?) -> Void) -> SocketSubscription {
        if var entry = entries[topic] {
            entry.holders += 1
            entries[topic] = entry
        } else {
            let stream = subscribe(topic)
            // The task captures only what it delivers to, so it does not keep the handler alive.
            let task = Task {
                for await message in stream {
                    deliver(message)
                }
            }
            entries[topic] = Entry(holders: 1, task: task)
        }
        return SocketSubscription(handler: self, topic: topic)
    }

    private func messageDelivery() -> @MainActor ((any Sendable)?) -> Void {
        { [messageBroadcast] message in
            if let messageWebsocketDTO = JSONDecoder.getTypeFromSocketMessage(type: MessageWebsocketDTO.self, message: message) {
                messageBroadcast.send(messageWebsocketDTO)
            }
        }
    }

    private func membershipBroadcast(courseId: Int) -> SocketBroadcast<ConversationWebsocketDTO> {
        if let broadcast = membershipBroadcasts[courseId] {
            return broadcast
        }
        let broadcast = SocketBroadcast<ConversationWebsocketDTO>()
        membershipBroadcasts[courseId] = broadcast
        return broadcast
    }
}
