//
//  QueuedMessageServer.swift
//  ArtemisKit
//

import Common
import Foundation
import UserStore

/// The server of a login session and its token, read while the session is current.
struct QueuedMessageServer: Equatable {
    let baseURL: URL
    let token: String?

    /// The token comes first from the session, like `APIClient` takes it, so a restored login works without cookies.
    @MainActor
    static func current() -> QueuedMessageServer? {
        let session = UserSessionFactory.shared
        guard let baseURL = session.institution?.baseURL else {
            return nil
        }
        let cookie = HTTPCookieStorage.shared.cookies(for: baseURL)?.first { $0.name == "jwt" }
        return QueuedMessageServer(baseURL: baseURL, token: session.getToken() ?? cookie?.value)
    }

    /// The request that creates the message, with the session's token as its only cookie.
    func request(for route: QueuedMessageRoute) -> URLRequest? {
        guard let token, let url = URL(string: route.resourceName, relativeTo: baseURL) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("jwt=\(token)", forHTTPHeaderField: "Cookie")
        return request
    }
}
