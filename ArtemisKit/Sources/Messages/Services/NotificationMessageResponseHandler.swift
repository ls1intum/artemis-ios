//
//  NotificationMessageResponseHandler.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 22.02.25.
//

import APIClient
import Common
import Notifications
import PushNotifications
import SharedModels
@preconcurrency import UserNotifications
import SwiftyBeaver
import UserStore

public struct NotificationMessageResponseHandler {
    /// Sends a reply from a notification to the thread of `parentPostId`. Returns whether the server accepted it.
    public static func handle(responseText: String,
                              info: PushNotificationCommunicationInfo,
                              parentPostId: Int) async -> Bool {
        var message = Message(id: Int64(parentPostId))
        message.conversation = .channel(conversation: .init(id: Int64(info.channelId)))
        let result = await MessagesServiceFactory.shared.sendAnswerMessage(for: info.courseId,
                                                                           message: message,
                                                                           content: responseText)
        if case .failure = result {
            return false
        }
        return true
    }

    /// Keeps a reply that may not have been sent as a draft of its thread, so the user can send it later.
    @MainActor
    static func keepAsDraft(responseText: String,
                            info: PushNotificationCommunicationInfo,
                            parentPostId: Int,
                            repository: MessagesRepository) -> AppendedSegment? {
        let host = UserSessionFactory.shared.institution?.baseURL?.host() ?? ""
        let key = draftKey(host: host, info: info, parentPostId: parentPostId)
        // If the draft cannot be stored, the reply is lost with the failed send; there is nobody to tell in the background.
        return try? repository.appendAnswerDraft(responseText, for: key)
    }

    /// Answer drafts belong to the root post of a thread, which is not the notified message for replies.
    static func draftKey(host: String, info: PushNotificationCommunicationInfo, parentPostId: Int) -> MessagesRepository.DraftKey {
        MessagesRepository.DraftKey(host: host,
                                    courseId: info.courseId,
                                    conversationId: info.channelId,
                                    messageId: parentPostId)
    }

    /// The key of a notification restored after a failed action, so that it goes back to Notification Center only.
    static let restoredKey = "restoredAfterFailedAction"

    /// A mute of one channel that is in progress. Every action that mutes the channel meanwhile shares its outcome.
    @MainActor
    final class ChannelMute {
        /// The tapped notifications to deliver again if muting fails.
        var tapped: [UNNotificationRequest]
        /// The login that started the mute.
        let session: NotificationActionSession

        init(tapped: UNNotificationRequest, session: NotificationActionSession) {
            self.tapped = [tapped]
            self.session = session
        }
    }

    struct ChannelKey: Hashable {
        let courseId: Int
        let channelId: Int
    }

    /// The mutes in progress, by channel. The app uses `shared`; a test uses an instance of its own, so that it shares no state.
    @MainActor
    final class ChannelMutes {
        static let shared = ChannelMutes()

        var running: [ChannelKey: (mute: ChannelMute, result: Task<Bool, Never>)] = [:]
    }

    /// Mutes the channel of the notification `request` and returns whether the server accepted it. Only then are the
    /// channel's notifications removed. Otherwise the tapped notification is delivered again without sound, so the
    /// message stays visible and the user can mute again; iOS may have removed it when the action was chosen.
    ///
    /// An action for a channel that is being muted already waits for that mute instead of sending its own, so a late
    /// failure cannot bring back a notification after the channel was muted. Once the login `session` ends, because the
    /// user signed out or switched account or server, no request is sent and no notification changes.
    @MainActor
    static func muteChannel(info: PushNotificationCommunicationInfo,
                            request: UNNotificationRequest,
                            notifications: DeliveredNotifications = UNUserNotificationCenter.current(),
                            channelMutes: ChannelMutes? = nil,
                            retryDelay: Duration = .seconds(2),
                            session: NotificationActionSession,
                            mute: @escaping () async -> NetworkResponse) async -> Bool {
        let channelMutes = channelMutes ?? .shared
        // An action from a login that ended must neither send nor join the mute of the next login.
        guard session.isCurrent else {
            return false
        }
        let key = ChannelKey(courseId: info.courseId, channelId: info.channelId)
        if let running = channelMutes.running[key], running.mute.session.isCurrent {
            running.mute.tapped.append(request)
            return await running.result.value
        }
        let channelMute = ChannelMute(tapped: request, session: session)
        let result = Task { @MainActor in
            let muted = await send(mute, retryDelay: retryDelay, session: session)
            await finish(channelMute, muted: muted, channelId: info.channelId, notifications: notifications)
            if channelMutes.running[key]?.mute === channelMute {
                channelMutes.running[key] = nil
            }
            return muted
        }
        channelMutes.running[key] = (channelMute, result)
        return await withTaskCancellationHandler {
            await result.value
        } onCancel: {
            result.cancel()
        }
    }

    /// Marks the conversation of the notification `request` as read and returns whether the server did it. Only then are
    /// the conversation's notifications removed. Otherwise the tapped notification is delivered again without sound,
    /// so the message stays visible and the user can try again; iOS may have removed it when the action was chosen.
    /// Once the login `session` ends, because the user signed out or switched account or server, no request is sent and
    /// no notification changes.
    @MainActor
    static func markAsRead(info: PushNotificationCommunicationInfo,
                           request: UNNotificationRequest,
                           notifications: DeliveredNotifications = UNUserNotificationCenter.current(),
                           retryDelay: Duration = .seconds(2),
                           session: NotificationActionSession,
                           markAsRead: () async -> NetworkResponse) async -> Bool {
        let isRead = await send(markAsRead, retryDelay: retryDelay, session: session)
        // The notifications belong to the login that received them, so the next one must not see them change.
        guard session.isCurrent else {
            return false
        }
        guard isRead else {
            await restore(request, in: notifications)
            if !session.isCurrent {
                await NotificationBadge(notifications: notifications).remove([request.identifier])
            }
            return false
        }
        let delivered = await notifications.deliveredRequests().filter {
            PushNotificationResponseHandler.getConversationId(from: $0.content.userInfo) == info.channelId
        }
        guard session.isCurrent else {
            return false
        }
        await NotificationBadge(notifications: notifications).remove(delivered.map(\.identifier))
        return true
    }

    /// Sends `request` of an action, and once more after a transient failure, unless the task is cancelled or the login ended.
    @MainActor
    private static func send(_ request: () async -> NetworkResponse,
                             retryDelay: Duration,
                             session: NotificationActionSession) async -> Bool {
        // The login may have ended before this task started, and the request would use the next one's credentials.
        guard session.isCurrent, !Task.isCancelled else {
            return false
        }
        var response = await request()
        if case .failure(let error) = response, isTransient(error), session.isCurrent {
            // Muting and marking as read set a state, so a second request cannot do harm. It covers a short outage of the
            // network or server.
            do {
                try await Task.sleep(for: retryDelay)
                if session.isCurrent {
                    response = await request()
                }
            } catch {
                log.info("A notification action was cancelled, so it is not tried again.")
            }
        }
        if case .success = response {
            return true
        }
        return false
    }

    /// Removes the channel's notifications after a mute, or delivers the tapped ones again after a failure. Nothing
    /// changes once the login ended, because its notifications must not change for the next account.
    @MainActor
    private static func finish(_ channelMute: ChannelMute,
                               muted: Bool,
                               channelId: Int,
                               notifications: DeliveredNotifications) async {
        let session = channelMute.session
        guard muted else {
            // An action that joins while a notification is restored is restored in this loop too.
            while session.isCurrent, !channelMute.tapped.isEmpty {
                let request = channelMute.tapped.removeFirst()
                await restore(request, in: notifications)
                if !session.isCurrent {
                    // The login ended while the notification was added, so it must not stay for the next one.
                    await NotificationBadge(notifications: notifications).remove([request.identifier])
                }
            }
            return
        }
        guard session.isCurrent else {
            return
        }
        let delivered = await notifications.deliveredRequests().filter {
            PushNotificationResponseHandler.getConversationId(from: $0.content.userInfo) == channelId
        }
        guard session.isCurrent else {
            return
        }
        await NotificationBadge(notifications: notifications).remove(delivered.map(\.identifier))
    }

    /// How a notification is presented while the app is in the foreground. A restored notification only goes back to
    /// Notification Center, where it stays so that the user can try again.
    public static func foregroundPresentation(of request: UNNotificationRequest) -> UNNotificationPresentationOptions {
        request.content.userInfo[restoredKey] as? Bool == true ? [.list] : [.banner, .badge, .sound]
    }

    /// Whether a failed request may succeed when it is sent again: no connection, a timeout, throttling or a server
    /// error. A status that `HTTPStatusCode` does not name, such as 408, 429 or 503, arrives without a code and counts
    /// as transient too, because repeating the request once is harmless.
    static func isTransient(_ error: Error) -> Bool {
        switch error as? APIClientError {
        case .networkError:
            return true
        case .httpURLResponseError(let statusCode, _):
            return statusCode == nil || statusCode == .internalServerError
        case .jhipsterError(let error):
            guard let status = error.status else {
                return false
            }
            return status == 408 || status == 429 || (500..<600).contains(status)
        default:
            return false
        }
    }

    /// Delivers `request` again under its identifier, so it replaces the notification if iOS kept it.
    private static func restore(_ request: UNNotificationRequest, in notifications: DeliveredNotifications) async {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            return
        }
        content.sound = nil
        content.interruptionLevel = .passive
        content.userInfo[restoredKey] = true
        // The copied badge counted the notifications of its first delivery, which may have changed since.
        await NotificationBadge(notifications: notifications).setBadge(of: content, identifier: request.identifier)
        do {
            try await notifications.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil))
        } catch {
            log.error("Could not restore the notification after its action failed: \(error)")
        }
    }

    public static func saveMessage(info: PushNotificationCommunicationInfo) async {
        let service = MessagesServiceFactory.shared
        let type = info.isReply ? PostType.answer : PostType.post
        _ = await service.addSavedPost(with: Int64(info.messageId), of: type)
    }
}
