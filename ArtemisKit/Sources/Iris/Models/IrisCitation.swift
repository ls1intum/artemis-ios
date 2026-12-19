import Foundation
import Navigation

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
    let entityId: Int
    let title: String
    let summary: String
    let page: Int?
    let attachmentVersion: Int?
    let isPinned: Bool

    private init?(type: Substring, id: Substring, body: Substring) {
        guard let entityId = Int(id), entityId > 0 else { return nil }
        let versionField = #/v(?<kind>[at])(?<number>[0-9]+)/#
        var fields = body.split(separator: ":", omittingEmptySubsequences: false)
        var version = fields.count >= 6 ? fields.last?.wholeMatch(of: versionField) : nil
        // Some historical slide markers omit the empty end timestamp.
        if fields.count >= 5, fields[1].isEmpty, !fields[2].isEmpty, Double(fields[2]) == nil,
           let suffix = fields.last?.wholeMatch(of: versionField), suffix.kind == "a",
           Int(fields[0]) != nil {
            fields.insert("", at: 2)
            version = suffix
        }
        guard fields.count >= 5 else { return nil }
        if version != nil { fields.removeLast() }
        self.entityId = entityId
        self.title = fields[3].trimmingCharacters(in: .whitespaces)
        self.summary = fields.dropFirst(4).joined(separator: ":").trimmingCharacters(in: .whitespaces)
        self.page = Int(fields[0]).flatMap { $0 > 0 ? $0 : nil }
        self.isPinned = version != nil
        self.attachmentVersion = version.flatMap { $0.kind == "a" ? Int($0.number) : nil }
        self.kind = type == "F" ? .faq
            : !fields[1].isEmpty || !fields[2].isEmpty ? .video
            : !fields[0].isEmpty ? .slide : .source
    }

    static func render(_ source: String, fallback: (Kind) -> String) -> (markdown: String, citations: [URL: [Self]]) {
        guard source.contains("[cite:") else { return (source, [:]) }
        var citations: [URL: [Self]] = [:]
        var markdown = ""
        var start = source.startIndex
        for group in groups(in: source) {
            guard let first = group.citations.first,
                  let url = URL(string: "iris-source://reference/\(citations.count)") else { continue }
            markdown += source[start..<group.range.lowerBound]
            citations[url] = group.citations
            let title = first.title.isEmpty ? fallback(first.kind) : first.title
            // CommonMark only accepts backslash escapes before ASCII punctuation.
            let escaped = title.replacing(#/[!-\/:-@\[-`{-~]/#) { "\\\($0.output)" }
            markdown += "[\(escaped)](\(url.absoluteString))"
            start = group.range.upperBound
        }
        markdown += source[start...]
        return (markdown, citations)
    }

    private static func groups(in source: String) -> [(range: Range<String.Index>, citations: [Self])] {
        let marker = #/\[cite:(?<type>[LF]):(?<id>[0-9]+):(?<body>[^\[\]\r\n]*)\]/#
        let protected = literalRanges(in: source)
        var groups: [(range: Range<String.Index>, citations: [Self])] = []
        for match in source.matches(of: marker) {
            let offset = source.utf8.distance(from: source.utf8.startIndex, to: match.range.lowerBound)
            let escapes = source[..<match.range.lowerBound].reversed().prefix { $0 == "\\" }.count
            guard !protected.contains(where: { $0.contains(offset) }), escapes.isMultiple(of: 2),
                  let citation = Self(type: match.type, id: match.id, body: match.body) else { continue }

            if let index = groups.indices.last {
                let previous = groups[index].range
                let gap = source[previous.upperBound..<match.range.lowerBound]
                if gap.allSatisfy(\.isWhitespace), gap.filter(\.isNewline).count < 2 {
                    groups[index].range = previous.lowerBound..<match.range.upperBound
                    groups[index].citations.append(citation)
                    continue
                }
            }
            groups.append((match.range, [citation]))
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
