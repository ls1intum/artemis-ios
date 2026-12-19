import Foundation
import os
@testable import Messages

/// A login session of the test's own, so that tests end sessions without changing the Keychain-backed shared one.
/// Like the shared session it is `Sendable`, because a request that runs off the main actor can end it.
final class LoginSessionStub: MessagesLoginSession, Sendable {
    private let current = OSAllocatedUnfairLock<UUID?>(initialState: UUID())

    var sessionID: UUID? {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }

    func performIfCurrent<T>(_ sessionID: UUID?, _ body: () throws -> T) rethrows -> T? {
        guard let sessionID, sessionID == self.sessionID else {
            return nil
        }
        return try body()
    }
}
