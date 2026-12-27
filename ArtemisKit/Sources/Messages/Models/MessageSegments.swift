import Foundation
import Navigation

/// The markdown of a message, split into the parts that other apps can read and the parts that need Artemis.
struct MessageSegments {
    enum Segment: Equatable {
        /// Markdown that is shared as it is written, including the web links in it.
        case text(String)
        /// Inline code or a fenced code block with its delimiters.
        case code(String)
        /// The name of something that has no web link, such as a mentioned user.
        case name(String)
        case link(label: String, url: String, isListed: Bool)
    }

    private let segments: [Segment]
    private let webLinks: ArtemisWebLinks

    init(markdown: String, courseId: Int, webLinks: ArtemisWebLinks) {
        self.segments = MessageSegmentParser(markdown: markdown, courseId: courseId, webLinks: webLinks).segments()
        self.webLinks = webLinks
    }

    /// The text with the title and web link of every reference and the label and URL of every link.
    var readableText: String {
        segments.map { segment in
            switch segment {
            case let .text(text), let .code(text), let .name(text):
                text
            case let .link(label, url, _):
                label.isEmpty || label == url ? url : "\(label) (\(url))"
            }
        }
        .joined()
    }

    /// The web links and references in the order they appear, without repeats. Files of the server are not listed.
    var links: [URL] {
        segments
            .flatMap { segment -> [URL] in
                switch segment {
                case let .text(text):
                    MessageLinks.urls(in: text)
                case let .link(_, url, isListed: true):
                    URL(string: url).map { [$0] } ?? []
                case .code, .name, .link:
                    []
                }
            }
            .filter { !webLinks.isFile($0) }
            .reduce(into: []) { links, url in
                if !links.contains(url) {
                    links.append(url)
                }
            }
    }
}
