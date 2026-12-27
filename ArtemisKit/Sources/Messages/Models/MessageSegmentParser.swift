import Foundation
import Navigation

/// Finds the code, Artemis references and markdown links in a message. Everything else stays text. The scan works on
/// single characters, because patterns with several lazy groups take minutes for crafted messages.
struct MessageSegmentParser {
    private typealias Found = (segment: MessageSegments.Segment, end: Int)

    /// The tags of the references, as in `[user]Ada Lovelace(ada)[/user]`.
    private enum Reference: String, CaseIterable {
        case user
        case channel
        case programming
        case modeling
        case quiz
        case text
        case fileUpload = "file-upload"
        case lecture
        case faq
        case attachment
        case lectureUnit = "lecture-unit"
        case slide
    }

    private let characters: [Character]
    private let courseId: Int
    private let webLinks: ArtemisWebLinks
    /// The index of the bracket that closes each opening one. They are matched once, because a message of many opening
    /// brackets would otherwise be read to the end of the line for each of them.
    private let closingBrackets: [Int: Int]
    /// Where the closing tags of references may start, for the same reason.
    private let closingTags: [Int]
    /// The end of the line of each index.
    private let lineEnds: [Int]

    init(markdown: String, courseId: Int, webLinks: ArtemisWebLinks) {
        let characters = Array(markdown)
        self.characters = characters
        self.courseId = courseId
        self.webLinks = webLinks
        self.closingBrackets = Self.matchBrackets(in: characters)
        self.closingTags = characters.indices.filter { characters[$0...].starts(with: ")[/") }
        self.lineEnds = Self.lineEnds(of: characters)
    }

    func segments() -> [MessageSegments.Segment] {
        var segments: [MessageSegments.Segment] = []
        var textStart = 0
        var index = 0
        while index < characters.count {
            guard let found = segment(at: index) else {
                index += textLength(at: index)
                continue
            }
            if textStart < index {
                segments.append(.text(String(characters[textStart..<index])))
            }
            segments.append(found.segment)
            index = found.end
            textStart = index
        }
        if textStart < characters.count {
            segments.append(.text(String(characters[textStart...])))
        }
        return segments
    }

    private func segment(at index: Int) -> Found? {
        if let end = fencedCodeEnd(at: index) ?? codeSpanEnd(at: index) {
            return (.code(String(characters[index..<end])), end)
        }
        switch characters[index] {
        case "[":
            return reference(at: index) ?? link(at: index, isImage: false)
        case "!" where character(at: index + 1) == "[":
            return link(at: index + 1, isImage: true)
        default:
            return nil
        }
    }

    /// How many characters at `index` are text for sure: a backslash with the character it escapes, or the backticks
    /// that no others close.
    private func textLength(at index: Int) -> Int {
        switch characters[index] {
        case "\\" where index + 1 < characters.count:
            2
        case "`":
            runLength(at: index)
        default:
            1
        }
    }

    private func character(at index: Int) -> Character? {
        characters.indices.contains(index) ? characters[index] : nil
    }

    private func runLength(at index: Int) -> Int {
        characters[index...].prefix { $0 == characters[index] }.count
    }

    private func endOfLine(from index: Int) -> Int {
        lineEnds[index]
    }

    private static func lineEnds(of characters: [Character]) -> [Int] {
        var lineEnds = Array(repeating: characters.count, count: characters.count + 1)
        for index in characters.indices.reversed() {
            lineEnds[index] = characters[index].isNewline ? index : lineEnds[index + 1]
        }
        return lineEnds
    }
}

// MARK: Code

private extension MessageSegmentParser {
    /// The end of the code block that starts with the line at `index`. A block that is not closed ends with the message.
    func fencedCodeEnd(at index: Int) -> Int? {
        guard index == 0 || characters[index - 1].isNewline, let fence = fence(at: index) else {
            return nil
        }
        // Inline code can start a line with three backticks too, but then it is closed on that line.
        guard characters[fence.lowerBound] != "`" || !characters[fence.upperBound..<endOfLine(from: fence.upperBound)].contains("`") else {
            return nil
        }
        var lineEnd = endOfLine(from: fence.upperBound)
        while lineEnd < characters.count {
            let line = lineEnd + 1
            lineEnd = endOfLine(from: line)
            if let closing = self.fence(at: line),
               characters[closing.lowerBound] == characters[fence.lowerBound],
               closing.count >= fence.count,
               characters[closing.upperBound..<lineEnd].allSatisfy(\.isWhitespace) {
                return lineEnd
            }
        }
        return characters.count
    }

    /// The three or more backticks or tildes at the start of a line, after at most three spaces.
    func fence(at line: Int) -> Range<Int>? {
        let start = line + characters[line...].prefix(3).prefix { $0 == " " }.count
        guard let marker = character(at: start), marker == "`" || marker == "~" else {
            return nil
        }
        let length = runLength(at: start)
        return length >= 3 ? start..<(start + length) : nil
    }

    /// The end of the inline code at `index`, which the same number of backticks closes in the same paragraph.
    func codeSpanEnd(at index: Int) -> Int? {
        guard characters[index] == "`" else {
            return nil
        }
        let length = runLength(at: index)
        var end = index + length
        while end < characters.count {
            if characters[end] == "`" {
                let closingLength = runLength(at: end)
                end += closingLength
                if closingLength == length {
                    return end
                }
            } else if characters[end].isNewline, character(at: end + 1)?.isNewline == true {
                return nil
            } else {
                end += 1
            }
        }
        return nil
    }
}

// MARK: References and links

private extension MessageSegmentParser {
    private func reference(at index: Int) -> Found? {
        guard let reference = Reference.allCases.first(where: { characters[index...].starts(with: "[\($0.rawValue)]") }) else {
            return nil
        }
        let start = index + reference.rawValue.count + 2
        let closingTag = Array(")[/\(reference.rawValue)]")
        guard let payloadEnd = closingTags.first(where: { $0 >= start && characters[$0...].starts(with: closingTag) }),
              payloadEnd < endOfLine(from: start),
              let payloadStart = openingParenthesis(of: payloadEnd, from: start) else {
            return nil
        }
        let name = String(characters[start..<payloadStart])
        let payload = String(characters[(payloadStart + 1)..<payloadEnd])
        return segment(for: reference, name: name, payload: payload).map { ($0, payloadEnd + closingTag.count) }
    }

    private func segment(for reference: Reference, name: String, payload: String) -> MessageSegments.Segment? {
        switch reference {
        case .user:
            return .name("@\(name)")
        case .attachment, .lectureUnit, .slide:
            return .name(name)
        case .channel:
            guard let id = Int64(payload) else {
                return nil
            }
            return .link(label: "#\(name)", url: webLinks.conversation(id: id, courseId: courseId).absoluteString, isListed: true)
        case .programming, .modeling, .quiz, .text, .fileUpload:
            return link(name: name, path: payload, pattern: #/\/courses\/\d+\/exercises\/\d+/#)
        case .lecture:
            return link(name: name, path: payload, pattern: #/\/courses\/\d+\/lectures\/\d+/#)
        case .faq:
            return link(name: name, path: payload, pattern: #/\/courses\/\d+\/faq\?faqId=\d+/#)
        }
    }

    private func link(name: String, path: String, pattern: Regex<Substring>) -> MessageSegments.Segment? {
        guard path.wholeMatch(of: pattern) != nil, let url = webLinks.resolve(path) else {
            return nil
        }
        return .link(label: name, url: url.absoluteString, isListed: true)
    }

    /// The parenthesis that `closing` closes, so that `Sort (hard)(/courses/1/exercises/2)` is split at the last pair.
    private func openingParenthesis(of closing: Int, from start: Int) -> Int? {
        var depth = 0
        for index in (start...closing).reversed() {
            if characters[index] == ")" {
                depth += 1
            } else if characters[index] == "(" {
                depth -= 1
                if depth == 0 {
                    return index
                }
            }
        }
        return nil
    }

    /// The markdown link or image whose label starts at `bracket`.
    private func link(at bracket: Int, isImage: Bool) -> Found? {
        guard let labelEnd = closingBrackets[bracket],
              character(at: labelEnd + 1) == "(",
              let end = closingBrackets[labelEnd + 1],
              let destination = destination(in: String(characters[(labelEnd + 2)..<end])) else {
            return nil
        }
        let label = String(characters[(bracket + 1)..<labelEnd])
        let isWebLink = destination.wholeMatch(of: #/(?i)https?:\/\/.+/#) != nil
        return (.link(label: label, url: destination, isListed: isWebLink && !isImage), end + 1)
    }

    /// Pairs the brackets and the parentheses that are opened and closed on the same line.
    private static func matchBrackets(in characters: [Character]) -> [Int: Int] {
        var closing: [Int: Int] = [:]
        var brackets: [Int] = []
        var parentheses: [Int] = []
        var index = 0
        while index < characters.count {
            switch characters[index] {
            case "\\":
                index += 1
            case "[":
                brackets.append(index)
            case "(":
                parentheses.append(index)
            case "]":
                if let opening = brackets.popLast() {
                    closing[opening] = index
                }
            case ")":
                if let opening = parentheses.popLast() {
                    closing[opening] = index
                }
            case let character where character.isNewline:
                brackets = []
                parentheses = []
            default:
                break
            }
            index += 1
        }
        return closing
    }

    /// The absolute URL in the parentheses of a link, without the optional title after it.
    private func destination(in source: String) -> String? {
        let source = source.trimmingCharacters(in: .whitespaces)
        let link: String
        if let match = source.wholeMatch(of: #/(?:<([^<>]+)>|([^\s<]\S*))(?:\s+["'(].*)?/#) {
            link = String(match.1 ?? match.2 ?? "")
        } else if source.hasPrefix("/api/") {
            // The path of an uploaded file can contain the spaces of its name.
            link = source
        } else {
            return nil
        }
        // A backslash before punctuation only escapes it.
        let unescaped = link.replacing(#/\\([[:punct:]])/#) { $0.1 }
        guard let url = webLinks.resolve(unescaped) else {
            return nil
        }
        return URL(string: unescaped)?.scheme == nil ? url.absoluteString : unescaped
    }
}
