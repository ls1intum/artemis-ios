import Foundation

/// The web links of a message that get a preview card.
enum MessageLinks {
    /// The server limits the previews of a message in the same way.
    static let maximumPreviews = 5

    private static let characters = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>()[]"))
    private static let trailingPunctuation = CharacterSet(charactersIn: ".,;:!?'\"")

    /// The links of `text` in the order they appear, without repeats. A link that is written as `<link>` was
    /// removed from the previews by the author.
    static func previewableURLs(in text: String) -> [URL] {
        var urls = [URL]()
        var searchStart = text.startIndex
        while urls.count < maximumPreviews, let found = nextLink(in: text, from: searchStart) {
            searchStart = found.range.upperBound
            guard !found.isRemovedFromPreviews, let url = URL(string: found.link), !urls.contains(url) else {
                continue
            }
            urls.append(url)
        }
        return urls
    }

    private struct Found {
        let link: String
        let range: Range<String.Index>
        let isRemovedFromPreviews: Bool
    }

    private static func nextLink(in text: String, from start: String.Index) -> Found? {
        guard let scheme = text.range(of: #"https?://"#, options: [.regularExpression, .caseInsensitive],
                                      range: start..<text.endIndex) else {
            return nil
        }
        var end = scheme.upperBound
        while end < text.endIndex, !text[end].unicodeScalars.contains(where: characters.contains) {
            end = text.index(after: end)
        }
        // Punctuation that ends a sentence is not part of the link.
        var linkEnd = end
        while linkEnd > scheme.upperBound,
              let last = text[..<linkEnd].last,
              last.unicodeScalars.allSatisfy(trailingPunctuation.contains) {
            linkEnd = text.index(before: linkEnd)
        }
        guard linkEnd > scheme.upperBound else {
            return Found(link: "", range: scheme.lowerBound..<end, isRemovedFromPreviews: true)
        }
        let isRemoved = scheme.lowerBound > text.startIndex
            && text[text.index(before: scheme.lowerBound)] == "<"
            && end < text.endIndex
            && text[end] == ">"
        return Found(link: String(text[scheme.lowerBound..<linkEnd]), range: scheme.lowerBound..<end,
                     isRemovedFromPreviews: isRemoved)
    }
}
