//
//  ExternalLinkPolicy.swift
//  ArtemisKit
//

import Foundation

/// Decides which links from content the app hands to the system. Messages, lectures and other course content can link
/// to any scheme, and the system would launch whichever app claims it, so only web links and e-mail links leave the app.
enum ExternalLinkPolicy {
    static func allowsOpening(_ url: URL) -> Bool {
        let url = url.absoluteURL
        switch url.scheme?.lowercased() {
        case "http", "https":
            // Credentials in a link disguise its real host, the same rule as for links into the app (NET-8).
            return url.user == nil && url.password == nil && !(url.host() ?? "").isEmpty
        case "mailto":
            return true
        default:
            return false
        }
    }
}
