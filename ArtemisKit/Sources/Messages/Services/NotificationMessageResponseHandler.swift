//
//  NotificationMessageResponseHandler.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 22.02.25.
//

import PushNotifications
import SharedModels
import UserNotifications
import UIKit
import UserStore

public struct NotificationMessageResponseHandler {
    /// Sends a reply from a notification. Returns whether the server accepted it.
    public static func handle(responseText: String, info: PushNotificationCommunicationInfo) async -> Bool {
        var message = Message(id: Int64(info.messageId))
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
                            repository: MessagesRepository) -> AppendedSegment? {
        let host = UserSessionFactory.shared.institution?.baseURL?.host() ?? ""
        let key = MessagesRepository.DraftKey(host: host,
                                              courseId: info.courseId,
                                              conversationId: info.channelId,
                                              messageId: info.messageId)
        return try? repository.appendAnswerDraft(responseText, for: key)
    }

    public static func muteChannel(info: PushNotificationCommunicationInfo) async {
        let service = MessagesServiceFactory.shared
        let courseId = info.courseId
        let channelId = info.channelId
        _ = await service.updateIsConversationMuted(for: courseId, and: Int64(channelId), isMuted: true)

        // Remove all notifications from muted channel
        let notifications = await UNUserNotificationCenter.current().deliveredNotifications()
        let notificationsForChannel = notifications.filter {
            PushNotificationResponseHandler.getConversationId(from: $0.request.content.userInfo) == channelId
        }.map { $0.request.identifier }

        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: notificationsForChannel)
    }

    public static func saveMessage(info: PushNotificationCommunicationInfo) async {
        let service = MessagesServiceFactory.shared
        let type = info.isReply ? PostType.answer : PostType.post
        _ = await service.addSavedPost(with: Int64(info.messageId), of: type)
    }
}

/// An action triggered from a notification: its work, and for replies how to keep the text if it may not have arrived.
public struct NotificationAction {
    let keep: (@MainActor (MessagesRepository) -> AppendedSegment?)?
    let perform: () async -> NotificationActionOperation.Outcome

    public static func reply(responseText: String, info: PushNotificationCommunicationInfo) -> NotificationAction {
        NotificationAction(keep: { repository in
            NotificationMessageResponseHandler.keepAsDraft(responseText: responseText, info: info, repository: repository)
        }, perform: {
            await NotificationMessageResponseHandler.handle(responseText: responseText, info: info) ? .sent : .failed
        })
    }

    public static func muteChannel(info: PushNotificationCommunicationInfo) -> NotificationAction {
        NotificationAction(keep: nil) {
            await NotificationMessageResponseHandler.muteChannel(info: info)
            return .done
        }
    }

    public static func saveMessage(info: PushNotificationCommunicationInfo) -> NotificationAction {
        NotificationAction(keep: nil) {
            await NotificationMessageResponseHandler.saveMessage(info: info)
            return .done
        }
    }
}

/// Coordinates one notification action with the time iOS grants in the background.
///
/// The action result and the expiry of the background time both call `finish(_:)`; only the first one counts. A reply
/// whose delivery failed or is unknown at expiry is kept as a draft exactly once. If a send that outlived the
/// background time succeeds after all, the kept draft is removed again, unless the user has changed it since.
@MainActor
public final class NotificationActionOperation {
    public enum Outcome {
        case sent
        case failed
        /// The background time ended before the action finished; the reply may or may not have arrived.
        case unconfirmed
        /// An action without anything to keep, such as muting.
        case done
    }

    private let repository: MessagesRepository
    private let finalize: () -> Void
    private var keep: (@MainActor (MessagesRepository) -> AppendedSegment?)?
    private var keptDraft: AppendedSegment?
    private var isFinished = false

    /// `finalize` tells iOS that the response was handled and ends the background task; it runs exactly once.
    public convenience init(finalize: @escaping () -> Void) {
        self.init(repository: .shared, finalize: finalize)
    }

    init(repository: MessagesRepository, finalize: @escaping () -> Void) {
        self.repository = repository
        self.finalize = finalize
    }

    func keepOnFailure(_ keep: @escaping @MainActor (MessagesRepository) -> AppendedSegment?) {
        self.keep = keep
    }

    public func finish(_ outcome: Outcome) {
        guard !isFinished else {
            if case .sent = outcome, let keptDraft {
                _ = try? repository.removeAppendedSegment(keptDraft)
                self.keptDraft = nil
            }
            return
        }
        isFinished = true
        switch outcome {
        case .failed, .unconfirmed:
            keptDraft = keep?(repository)
        case .sent, .done:
            break
        }
        finalize()
    }
}

extension NotificationActionOperation {
    /// Runs a notification action to its end before calling `completionHandler`. On a locked device the app only runs
    /// in the background, so the work runs in a background task. The draft fallback of a reply is registered before
    /// the task starts; if the system grants no background time or the time runs out, the operation finishes as
    /// unconfirmed and keeps the reply as a draft.
    public static func run(_ action: NotificationAction, completionHandler: @escaping () -> Void) {
        run(action,
            repository: .shared,
            completionHandler: completionHandler,
            beginBackgroundTask: { expirationHandler in
                UIApplication.shared.beginBackgroundTask(withName: "NotificationAction", expirationHandler: expirationHandler)
            },
            endBackgroundTask: { UIApplication.shared.endBackgroundTask($0) })
    }

    static func run(_ action: NotificationAction,
                    repository: MessagesRepository,
                    completionHandler: @escaping () -> Void,
                    beginBackgroundTask: (@escaping @Sendable () -> Void) -> UIBackgroundTaskIdentifier,
                    endBackgroundTask: @escaping (UIBackgroundTaskIdentifier) -> Void) {
        var backgroundTask = UIBackgroundTaskIdentifier.invalid
        let operation = NotificationActionOperation(repository: repository) {
            completionHandler()
            if backgroundTask != .invalid {
                endBackgroundTask(backgroundTask)
                backgroundTask = .invalid
            }
        }
        if let keep = action.keep {
            operation.keepOnFailure(keep)
        }
        backgroundTask = beginBackgroundTask {
            MainActor.assumeIsolated {
                operation.finish(.unconfirmed)
            }
        }
        if backgroundTask == .invalid {
            // Without background time the request may be suspended at any moment.
            operation.finish(.unconfirmed)
        }
        Task { @MainActor in
            operation.finish(await action.perform())
        }
    }
}
