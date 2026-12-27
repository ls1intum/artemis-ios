import Foundation
import Navigation

/// Follows the web client's reading of `[cite:TYPE:ID:PAGE:START:END:KEYWORD:SUMMARY]` with an optional trailing version field,
/// so both clients show the same bubbles for the same answer.
struct IrisCitation {
    enum Kind {
        case slide, video, faq, source

        var symbol: String {
            switch self {
            case .slide: "doc.text"
            case .video: "play.fill"
            case .faq: "questionmark.circle"
            case .source: "link"
            }
        }
    }

    let kind: Kind
    let entityId: String
    let title: String
    let summary: String
    let page: Int?
    let attachmentVersion: Int?
    let isPinned: Bool
    /// Only a page or a start time can be navigated to.
    let hasPosition: Bool

    private init(type: Substring, id: Substring, fields body: Substring) {
        var fields = body.split(separator: ":", omittingEmptySubsequences: false)
        // A version field needs the full field count, and its tag tells it apart from a summary ending in a number.
        let version = fields.count >= 6 ? fields.last?.wholeMatch(of: #/v(?<kind>[at])(?<number>[0-9]+)/#) : nil
        if version != nil { fields.removeLast() }
        let (page, start, end) = (fields[0], fields[1], fields[2])
        self.entityId = String(id)
        self.title = fields[3].trimmingCharacters(in: .whitespacesAndNewlines)
        self.summary = fields.dropFirst(4).joined(separator: ":").trimmingCharacters(in: .whitespacesAndNewlines)
        self.page = Int(page).flatMap { $0 > 0 ? $0 : nil }
        self.isPinned = version != nil
        self.attachmentVersion = version.flatMap { $0.kind == "a" ? Int($0.number) : nil }
        self.hasPosition = !page.isEmpty || !start.isEmpty
        self.kind = type == "F" ? .faq : !start.isEmpty || !end.isEmpty ? .video : !page.isEmpty ? .slide : .source
    }

    /// Like the web client, only lecture citations get metadata, so an FAQ citation never opens.
    /// An FAQ id may equal a lecture unit id.
    func lectureMetadata(in metadata: [Int: IrisCitationMetaDTO]) -> IrisCitationMetaDTO? {
        kind == .faq ? nil : Int(entityId).flatMap { metadata[$0] }
    }

    /// Plain text for copying and sharing. Markers are removed as by `removeCitationBlocks` in the web client,
    /// except inside code, where they are shown as written.
    static func removingMarkers(from source: String) -> String {
        var text = ""
        var start = source.startIndex
        // Each marker on its own, so the whitespace between adjacent markers stays.
        for marker in markers(in: source) {
            text += source[start..<marker.range.lowerBound]
            start = marker.range.upperBound
        }
        text += source[start...]
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func render(_ source: String, fallback: (Kind) -> String) -> (markdown: String, citations: [URL: [Self]]) {
        guard source.contains("[cite:") else { return (source, [:]) }
        var citations: [URL: [Self]] = [:]
        var markdown = ""
        var start = source.startIndex
        for group in groups(in: source) {
            guard let url = URL(string: "iris-source://reference/\(citations.count)") else { continue }
            markdown += source[start..<group.range.lowerBound]
            citations[url] = group.citations
            let title = group.first.title.isEmpty ? fallback(group.first.kind) : group.first.title
            // CommonMark only accepts backslash escapes before ASCII punctuation.
            let escaped = title.replacing(#/[!-\/:-@\[-`{-~]/#) { "\\\($0.output)" }
            markdown += "[\(escaped)](\(url.absoluteString))"
            start = group.range.upperBound
        }
        markdown += source[start...]
        return (markdown, citations)
    }

    /// Adjacent markers that render as one bubble, led by the first.
    private struct Group {
        var range: Range<String.Index>
        let first: IrisCitation
        var others: [IrisCitation] = []

        var citations: [IrisCitation] { [first] + others }
    }

    private static func markers(in source: String) -> [(range: Range<String.Index>, citation: Self)] {
        // Keep in sync with CITATION_REGEX in the web client's iris-citation-text.model.ts.
        let marker = #/\[cite:(?<type>[LF]):(?<id>[^:\[\]]+):(?<fields>(?:[^:\[\]]*:){4}[^\[\]]*)\]/#
        let protected = literalRanges(in: source)
        return source.matches(of: marker).compactMap { match in
            let offset = source.utf8.distance(from: source.utf8.startIndex, to: match.range.lowerBound)
            let escapes = source[..<match.range.lowerBound].reversed().prefix { $0 == "\\" }.count
            guard !protected.contains(where: { $0.contains(offset) }), escapes.isMultiple(of: 2) else { return nil }
            return (match.range, Self(type: match.type, id: match.id, fields: match.fields))
        }
    }

    /// The web client groups markers separated only by spaces. It renders a line break as `<br>`, which ends a group.
    private static func groups(in source: String) -> [Group] {
        var groups: [Group] = []
        for (range, citation) in markers(in: source) {
            if let index = groups.indices.last,
               source[groups[index].range.upperBound..<range.lowerBound].allSatisfy({ $0.isWhitespace && !$0.isNewline }) {
                groups[index].range = groups[index].range.lowerBound..<range.upperBound
                groups[index].others.append(citation)
            } else {
                groups.append(Group(range: range, first: citation))
            }
        }
        return groups
    }

    private static func literalRanges(in source: String) -> [Range<Int>] {
        // Markdown source positions distinguish citation prose from examples inside code and links.
        guard let parsed = try? AttributedString(markdown: source, options: .init(appliesSourcePositionAttributes: true)) else { return [] }
        // CommonMark reports one-based lines and byte columns.
        var lineOffsets = [0]
        for (index, byte) in source.utf8.enumerated() where byte == 10 {
            lineOffsets.append(index + 1)
        }
        return parsed.runs.compactMap { run -> Range<Int>? in
            let inCodeBlock = run.presentationIntent?.components.contains {
                if case .codeBlock = $0.kind { return true }
                return false
            } ?? false
            guard inCodeBlock || run.inlinePresentationIntent?.contains(.code) == true || run.link != nil,
                  let position = run.markdownSourcePosition,
                  lineOffsets.indices.contains(position.startLine - 1),
                  lineOffsets.indices.contains(position.endLine - 1) else { return nil }
            let start = lineOffsets[position.startLine - 1] + position.startColumn - 1
            let end = lineOffsets[position.endLine - 1] + position.endColumn
            return start < end ? start..<end : nil
        }
    }

    func target(verifiedAttachmentVersion: Int?) -> LectureMediaTarget {
        let versionMatches = attachmentVersion.map { $0 > 0 && $0 == verifiedAttachmentVersion } ?? false
        return LectureMediaTarget(unitId: Int64(entityId), page: kind == .slide && (!isPinned || versionMatches) ? page : nil,
                                  preferredMedia: kind == .slide ? .slides : kind == .video ? .video : nil)
    }
}
