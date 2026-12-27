import Common
import Foundation
import SharedModels
import UserStore

/// The login that opened a medium. The medium must not be shown to another account or for another server.
struct LectureMediaSession {
    let account: String
    let origin: URL
    let token: String?
    /// Every login has its own identifier. The token cannot tell logins apart, because the server renews it during a login.
    var sessionID: UUID?

    static func capture() -> Self? {
        let session = UserSessionFactory.shared
        guard session.isLoggedIn, !session.tokenExpired,
              let account = session.user?.login ?? session.username, let origin = session.institution?.baseURL,
              LectureMediaOrigin.normalized(origin) != nil else { return nil }
        return Self(account: account, origin: origin, token: session.getToken(), sessionID: session.sessionID)
    }

    var isCurrent: Bool { Self.capture().map(isSameLogin) == true }

    /// Uses the renewed token of the same login, as the captured one expires while a medium stays open.
    var policy: LectureMediaRequestPolicy { policy(for: .capture()) }

    func policy(for login: Self?) -> LectureMediaRequestPolicy {
        guard let login, isSameLogin(as: login) else { return .init(origin: origin, token: token) }
        return .init(origin: origin, token: login.token ?? token)
    }

    private func isSameLogin(as login: Self) -> Bool {
        login.sessionID == sessionID && login.account == account && login.origin == origin
    }

    func progress(identity: String) -> LectureMediaProgress {
        LectureMediaProgress(account: account, server: origin, identity: identity)
    }
}

enum LectureMediaError: LocalizedError {
    case invalidURL, sessionChanged, response(Int), invalidDocument, unavailable

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "This media link is invalid."
        case .sessionChanged: return "Your session changed or expired. Close this media and sign in again."
        case .response(let status) where status == 401 || status == 403:
            return "Access to this media was denied. Sign in again or open it in your browser."
        case .response: return "The media could not be loaded. Try again or open it in your browser."
        case .invalidDocument: return "This PDF could not be opened. You can export the file to another app."
        case .unavailable: return "This media could not be played. Try again or open it in your browser."
        }
    }
}

/// A private cookie/credential store avoids the domain-wide JWT cookie installed by APIClient.
final class LectureMediaDownloader: Sendable {
    let policy: LectureMediaRequestPolicy

    init(policy: LectureMediaRequestPolicy) { self.policy = policy }

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        return configuration
    }

    func data(from url: URL) async throws -> (Data, HTTPURLResponse) {
        guard LectureMediaSource.classify(url) != .invalid else { throw LectureMediaError.invalidURL }
        let session = URLSession(configuration: Self.configuration())
        defer { session.finishTasksAndInvalidate() }
        let redirects = RedirectDelegate(policy: policy)
        let (data, response) = try await session.data(for: policy.request(for: url), delegate: redirects)
        guard let response = response as? HTTPURLResponse else { throw LectureMediaError.unavailable }
        guard (200..<300).contains(response.statusCode) else { throw LectureMediaError.response(response.statusCode) }
        return (data, response)
    }

    /// A redirect chain owns its policy so concurrent/repeated downloads remain independent.
    /// `@unchecked Sendable` because `URLSession` calls the delegate for one task serially, and no other code uses the instance.
    private final class RedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private var policy: LectureMediaRequestPolicy
        init(policy: LectureMediaRequestPolicy) { self.policy = policy }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard let source = response.url, let destination = request.url else { completionHandler(nil); return }
            if !LectureMediaOrigin.matches(policy.origin, source) || !LectureMediaOrigin.matches(policy.origin, destination) {
                policy = .init(origin: policy.origin, token: nil)
            }
            guard var redirected = policy.redirect(from: source, to: destination) else { completionHandler(nil); return }
            redirected.setValue(task.originalRequest?.value(forHTTPHeaderField: "Range"), forHTTPHeaderField: "Range")
            completionHandler(redirected)
        }
    }
}
