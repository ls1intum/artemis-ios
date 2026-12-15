//
//  NotificationActionSession.swift
//  ArtemisKit
//

import Common
import Extensions
import Observation
import SharedModels
import Synchronization
import UserStore

/// The login in which a notification action was chosen. Work of the action may only continue while this login lasts.
///
/// The username is only stored when the user asked to be remembered, so the account comes from the signed-in user. The
/// login ends at the first change of the login state, the account or the server, so that logging out and in again,
/// even to the same account, also ends it.
@MainActor
final class NotificationActionSession {
    private let session: UserSession
    private let identity: UserSessionIdentity
    private let userId: Int64?
    private let ended = Mutex(false)

    init(_ session: UserSession = UserSessionFactory.shared) {
        self.session = session
        identity = UserSessionIdentity(session)
        userId = session.user?.id
        withObservationTracking {
            _ = UserSessionIdentity(session)
        } onChange: { [weak self] in
            self?.ended.withLock { $0 = true }
        }
    }

    /// Whether the login in which the action was chosen is still the current one.
    var isCurrent: Bool {
        !ended.withLock { $0 } && UserSessionIdentity(session) == identity && session.user?.id == userId
    }
}
