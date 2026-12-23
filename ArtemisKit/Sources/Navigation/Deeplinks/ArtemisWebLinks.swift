import Common
import Foundation
import UserStore

/// Builds the links of the web client, which are shared out of the app and which ``DeeplinkHandler`` opens again. The
/// links of messages and answers are the ones that the server puts into its notifications.
public struct ArtemisWebLinks: Sendable {
    private let serverURL: URL

    public init(serverURL: URL) {
        self.serverURL = serverURL
    }

    /// The links of the signed-in server.
    public init?(session: UserSession = UserSessionFactory.shared) {
        guard let serverURL = session.institution?.baseURL else {
            return nil
        }
        self.init(serverURL: serverURL)
    }

    public func course(id: Int) -> URL {
        serverURL.appending(path: "courses/\(id)")
    }

    public func exercise(id: Int, courseId: Int) -> URL {
        course(id: courseId).appending(path: "exercises/\(id)")
    }

    public func lecture(id: Int, courseId: Int) -> URL {
        course(id: courseId).appending(path: "lectures/\(id)")
    }

    public func conversation(id: Int64, courseId: Int) -> URL {
        course(id: courseId)
            .appending(path: "communication")
            .appending(queryItems: [URLQueryItem(name: "conversationId", value: "\(id)")])
    }

    public func message(id: Int64, conversationId: Int64, courseId: Int) -> URL {
        conversation(id: conversationId, courseId: courseId)
            .appending(queryItems: [URLQueryItem(name: "focusPostId", value: "\(id)")])
    }

    /// The link to the thread of the message with the answer highlighted.
    public func answer(id: Int64, messageId: Int64, conversationId: Int64, courseId: Int) -> URL {
        message(id: messageId, conversationId: conversationId, courseId: courseId)
            .appending(queryItems: [
                URLQueryItem(name: "openThreadOnFocus", value: "1"),
                URLQueryItem(name: "messageId", value: "\(messageId)"),
                URLQueryItem(name: "focusReplyId", value: "\(id)")
            ])
    }

    /// Resolves a link from content, which may be relative. A path belongs below the server, also when the server
    /// itself is reached below a path.
    public func resolve(_ link: String) -> URL? {
        let isPath = link.hasPrefix("/") && !link.hasPrefix("//")
        return URL(string: isPath ? String(link.dropFirst()) : link,
                   relativeTo: serverURL.appending(path: "", directoryHint: .isDirectory))?.absoluteURL
    }

    /// Whether `url` leads to a file on the server, which only a signed-in user can open.
    public func isFile(_ url: URL) -> Bool {
        guard url.host()?.lowercased() == serverURL.host()?.lowercased() else {
            return false
        }
        return ["api/core/files/", "api/files/"].contains { path in
            resolve(path).map { url.path(percentEncoded: true).hasPrefix($0.path(percentEncoded: true)) } == true
        }
    }
}
