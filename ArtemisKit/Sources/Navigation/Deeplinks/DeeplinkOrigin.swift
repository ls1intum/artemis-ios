//
//  DeeplinkOrigin.swift
//  ArtemisKit
//

import Foundation

/// Where a link points to, compared with the server the user is signed in to (NET-8).
enum DeeplinkOrigin: Equatable {
    /// Same scheme, host and port as the signed-in server, without credentials.
    case current
    /// A web link of another server.
    case otherServer
    /// Not a web link the app may open, for example one with embedded credentials or another scheme.
    case invalid

    init(url: URL, serverURL: URL?) {
        guard url.user == nil,
              url.password == nil,
              let scheme = url.scheme?.lowercased(),
              let port = Self.port(of: url),
              let host = url.host()?.lowercased(),
              !host.isEmpty else {
            self = .invalid
            return
        }
        guard let serverURL, host == serverURL.host()?.lowercased() else {
            self = .otherServer
            return
        }
        // The same host on another scheme or port is another origin, so the app must not open it with the session.
        let isSameServer = scheme == serverURL.scheme?.lowercased() && port == Self.port(of: serverURL)
        self = isSameServer ? .current : .invalid
    }

    /// The explicit port, or the default port of a web scheme. `nil` for schemes other than http and https.
    private static func port(of url: URL) -> Int? {
        switch url.scheme?.lowercased() {
        case "https":
            return url.port ?? 443
        case "http":
            return url.port ?? 80
        default:
            return nil
        }
    }
}
