import Foundation

/// The web links in the text of a message.
enum MessageLinks {
    /// The server limits the previews of a message in the same way.
    static let maximumPreviews = 5

    private static let characters = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>()[]"))
    private static let trailingPunctuation = CharacterSet(charactersIn: ".,;:!?'\"")

    /// The links of `text` in the order they appear, without repeats. A link that is written as `<link>` was
    /// removed from the previews by the author.
    static func previewableURLs(in text: String) -> [URL] {
        urls(in: text, limit: maximumPreviews) { !$0.isRemovedFromPreviews }
    }

    /// All links of `text` in the order they appear, without repeats, also the ones without a preview.
    static func urls(in text: String) -> [URL] {
        urls(in: text, limit: .max) { _ in true }
    }

    private static func urls(in text: String, limit: Int, where isIncluded: (Found) -> Bool) -> [URL] {
        var urls = [URL]()
        var searchStart = text.startIndex
        while urls.count < limit, let found = nextLink(in: text, from: searchStart) {
            searchStart = found.range.upperBound
            guard isIncluded(found), let url = URL(string: found.link), !urls.contains(url) else {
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
        let end = endOfLink(in: text, from: scheme.upperBound)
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

    /// Parentheses belong to the link if they are opened in it, as in `https://en.wikipedia.org/wiki/Foo_(bar)`.
    private static func endOfLink(in text: String, from start: String.Index) -> String.Index {
        var end = start
        var openParentheses = 0
        while end < text.endIndex {
            if text[end] == "(" {
                openParentheses += 1
            } else if text[end] == ")", openParentheses > 0 {
                openParentheses -= 1
            } else if text[end].unicodeScalars.contains(where: characters.contains) {
                break
            }
            end = text.index(after: end)
        }
        return end
    }
}
