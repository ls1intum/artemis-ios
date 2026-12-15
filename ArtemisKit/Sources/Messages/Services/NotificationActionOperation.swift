//
//  NotificationActionOperation.swift
//  ArtemisKit
//

import UIKit
import UserStore

/// Coordinates one notification action with the time iOS grants in the background.
///
/// The action result and the expiry of the background time both call `finish(_:)`; only the first one counts. A reply
/// whose delivery failed or is unknown at expiry is kept as a draft exactly once. If a send that outlived the
/// background time succeeds after all, the kept draft is removed again, unless the user has changed it since. The action
/// belongs to the login session of its notification: its requests are only sent, and its draft only changed, while that
/// session lasts, so an action of one account never acts as the next.
@MainActor
public final class NotificationActionOperation {
    public enum Outcome: Sendable {
        case sent
        case failed
        /// The background time ended before the action finished; the reply may or may not have arrived.
        case unconfirmed
        /// An action without anything to keep, such as muting.
        case done
    }

    private let repository: MessagesRepository
    private let session: NotificationActionSession
    private let finalize: () -> Void
    private var keep: (@MainActor @Sendable (MessagesRepository) -> AppendedSegment?)?
    private var keptDraft: AppendedSegment?
    private var isFinished = false

    /// `finalize` tells iOS that the response was handled and ends the background task; it runs exactly once.
    init(repository: MessagesRepository, session: NotificationActionSession, finalize: @escaping () -> Void) {
        self.repository = repository
        self.session = session
        self.finalize = finalize
    }

    func keepOnFailure(_ keep: @escaping @MainActor @Sendable (MessagesRepository) -> AppendedSegment?) {
        self.keep = keep
    }

    public func finish(_ outcome: Outcome) {
        guard !isFinished else {
            if case .sent = outcome, let keptDraft {
                // A draft that cannot be removed stays as a harmless duplicate the user can delete.
                _ = try? session.performIfCurrent { try repository.removeAppendedSegment(keptDraft) }
                self.keptDraft = nil
            }
            return
        }
        isFinished = true
        switch outcome {
        case .failed, .unconfirmed:
            // A reply of an ended session is not kept, so it never becomes a draft of the next account.
            if let keep, let kept = session.performIfCurrent({ keep(repository) }) {
                keptDraft = kept
            }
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
        let operation = NotificationActionOperation(repository: repository, session: action.session) {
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
            // `APIClient` checks right before every request of the action that the session of its notification lasts.
            operation.finish(await UserSession.withRequiredSession(action.session.sessionID) {
                await action.perform()
            })
        }
    }
}
