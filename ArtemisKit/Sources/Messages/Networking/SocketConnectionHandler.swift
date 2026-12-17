//
//  SocketConnectionHandler.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 15.11.24.
//

import APIClient
import Foundation

@MainActor
final class SocketConnectionHandler {
    private let stompClient = ArtemisStompClient.shared
    private let messageBroadcast = SocketBroadcast<MessageWebsocketDTO>()
    private let conversationBroadcast = SocketBroadcast<ConversationWebsocketDTO>()

    private var channelSubscription: Task<(), Never>?
    private var conversationSubscription: Task<(), Never>?
    private var membershipSubscription: Task<(), Never>?

    static let shared = SocketConnectionHandler()

    private init() {}

    /// Messages of the channel and conversation topics. Every call returns a stream of its own.
    func messages() -> AsyncStream<MessageWebsocketDTO> {
        messageBroadcast.stream()
    }

    /// Changes of the membership in conversations. Every call returns a stream of its own.
    func conversations() -> AsyncStream<ConversationWebsocketDTO> {
        conversationBroadcast.stream()
    }

    /// Changes of the websocket connection. Every call returns a stream of its own.
    func connectionEvents() -> AsyncStream<ArtemisStompConnectionEvent> {
        stompClient.connectionEvents()
    }

    /// The state of the websocket connection: the current one first, then every change. Every call returns a stream of its own.
    func connectionStates() -> AsyncStream<ArtemisStompConnectionState> {
        stompClient.connectionStates()
    }

    func cancelSubscriptions() {
        channelSubscription?.cancel()
        conversationSubscription?.cancel()
        membershipSubscription?.cancel()

        channelSubscription = nil
        conversationSubscription = nil
        membershipSubscription = nil
    }

    func subscribeToChannelNotifications(courseId: Int) {
        guard channelSubscription == nil else {
            return
        }

        let topic = WebSocketTopic.makeChannelNotifications(courseId: courseId)

        channelSubscription = Task { [weak self] in
            guard let self else {
                return
            }

            let stream = stompClient.subscribe(to: topic)

            for await message in stream {
                guard let messageWebsocketDTO = JSONDecoder.getTypeFromSocketMessage(type: MessageWebsocketDTO.self, message: message) else {
                    continue
                }
                messageBroadcast.send(messageWebsocketDTO)
            }
        }
    }

    func subscribeToConversationNotifications(userId: Int64) {
        guard conversationSubscription == nil else {
            return
        }

        let topic = WebSocketTopic.makeConversationNotifications(userId: userId)

        conversationSubscription = Task { [weak self] in
            guard let self else {
                return
            }

            let stream = stompClient.subscribe(to: topic)

            for await message in stream {
                guard let messageWebsocketDTO = JSONDecoder.getTypeFromSocketMessage(type: MessageWebsocketDTO.self, message: message) else {
                    continue
                }
                messageBroadcast.send(messageWebsocketDTO)
            }
        }
    }

    func subscribeToMembershipNotifications(courseId: Int, userId: Int64) {
        guard membershipSubscription == nil else {
            return
        }

        let topic = WebSocketTopic.makeConversationMembershipNotifications(courseId: courseId, userId: userId)
        membershipSubscription = Task { [weak self] in
            guard let self else {
                return
            }

            let stream = stompClient.subscribe(to: topic)

            for await message in stream {
                guard let conversationWebsocketDTO = JSONDecoder.getTypeFromSocketMessage(type: ConversationWebsocketDTO.self, message: message) else {
                    continue
                }
                conversationBroadcast.send(conversationWebsocketDTO)
            }
        }
    }
}
