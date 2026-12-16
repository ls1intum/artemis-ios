//
//  NotificationActionSession.swift
//  ArtemisKit
//

import Common
import Foundation
import UserStore

/// The login session in which a notification action was chosen. Work of the action may only continue while this
/// session lasts.
///
/// Every login begins a new session, also for the same account, so logging out and in again ends it too. A missing
/// session never lasts.
@MainActor
final class NotificationActionSession {
    private let session: MessagesLoginSession
    let sessionID: UUID?

    init(sessionID: UUID?, session: MessagesLoginSession = UserSessionFactory.shared) {
        self.session = session
        self.sessionID = sessionID
    }

    /// The session that is current now.
    convenience init(_ session: MessagesLoginSession = UserSessionFactory.shared) {
        self.init(sessionID: session.sessionID, session: session)
    }

    /// Whether the login session in which the action was chosen is still the current one.
    var isCurrent: Bool {
        performIfCurrent { true } ?? false
    }

    /// Runs `body` only while the login session lasts, and returns `nil` otherwise. No session begins or ends while
    /// `body` runs.
    func performIfCurrent<T>(_ body: () throws -> T) rethrows -> T? {
        try session.performIfCurrent(sessionID, body)
    }
}
