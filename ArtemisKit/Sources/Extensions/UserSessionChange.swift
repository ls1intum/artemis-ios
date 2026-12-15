import Common
import SwiftUI
import UserStore

/// The values of the user session that decide whether work for an account may continue.
///
/// They are cheap to read, so a view can read them in its `body`. SwiftUI then updates the view when one of them changes,
/// which `UserSession` being `@Observable` makes possible.
public struct UserSessionIdentity: Equatable, Sendable {
    let isLoggedIn: Bool
    let tokenExpired: Bool
    let username: String?
    let institution: InstitutionIdentifier?

    @MainActor
    public init(_ session: UserSession = UserSessionFactory.shared) {
        isLoggedIn = session.isLoggedIn
        tokenExpired = session.tokenExpired
        username = session.username
        institution = session.institution
    }
}

public extension View {
    /// Calls `action` when the account, the server or the login state of the user session changes.
    func onUserSessionChange(perform action: @escaping () -> Void) -> some View {
        modifier(UserSessionChangeModifier(action: action))
    }
}

private struct UserSessionChangeModifier: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: UserSessionIdentity()) {
            action()
        }
    }
}
