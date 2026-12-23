import Foundation

/// The title and the web link of a screen, as they are shared out of the app.
public struct SharedWebLink: Equatable, Sendable {
    public let title: String?
    public let url: URL

    public init(title: String?, url: URL) {
        self.title = title
        self.url = url
    }

    public var text: String {
        guard let title, !title.allSatisfy(\.isWhitespace) else {
            return url.absoluteString
        }
        return "\(title)\n\n\(url.absoluteString)"
    }
}
