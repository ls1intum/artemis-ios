import Foundation
import UserStore

/// The login session that drafts and queued messages are written for.
///
/// `UserSession` cannot be created or subclassed outside the core modules, so this is what lets tests end a session
/// of their own.
protocol MessagesLoginSession: AnyObject {
    /// The current login session, or `nil` while logged out.
    var sessionID: UUID? { get }

    /// Runs `body` only while `sessionID` is the current login session, and returns `nil` otherwise. No session
    /// begins or ends while `body` runs.
    func performIfCurrent<T>(_ sessionID: UUID?, _ body: () throws -> T) rethrows -> T?
}

extension UserSession: MessagesLoginSession {}
