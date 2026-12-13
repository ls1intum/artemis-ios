import Foundation
@testable import Messages

/// A login session of the test's own, so that tests end sessions without changing the Keychain-backed shared one.
final class LoginSessionStub: MessagesLoginSession {
    var sessionID: UUID? = UUID()

    func performIfCurrent<T>(_ sessionID: UUID?, _ body: () throws -> T) rethrows -> T? {
        guard let sessionID, sessionID == self.sessionID else {
            return nil
        }
        return try body()
    }
}
