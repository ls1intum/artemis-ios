import Foundation

enum ReviewScore {
    /// Artemis allows between 0 and 10 decimals for scores.
    static func clampedPrecision(_ precision: Int?) -> Int {
        min(10, max(0, precision ?? 1))
    }

    static func rounded(_ value: Double, precision: Int) -> Double {
        guard value.isFinite, let decimal = Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX")), !decimal.isNaN else { return value }
        var multiplier = Decimal(1)
        for _ in 0..<clampedPrecision(precision) { multiplier *= 10 }
        // Lodash shifts the decimal exponent before Math.round; a binary multiply loses 1.005's tie.
        // floor(x + 0.5) also preserves Math.round's negative-half direction.
        var shifted = decimal * multiplier + Decimal(1) / 2
        var integer = Decimal()
        NSDecimalRound(&integer, &shifted, 0, .down)
        return Double(NSDecimalNumber(decimal: integer / multiplier).stringValue) ?? value
    }

    static func points(score: Double?, maximum: Double?, precision: Int) -> Double? {
        guard let score, let maximum, score.isFinite, maximum.isFinite else { return nil }
        return rounded(score * maximum / 100, precision: precision)
    }
}

struct ReviewCodeLocation {
    let file: String
    let firstLine: Int
    let lastLine: Int

    init?(reference: String) {
        guard reference.hasPrefix("file:"), let separator = reference.range(of: "_line:", options: .backwards) else { return nil }
        let file = String(reference.dropFirst(5).prefix(upTo: separator.lowerBound))
        let parts = reference[separator.upperBound...].split(separator: "-", omittingEmptySubsequences: false)
        guard !file.isEmpty, parts.count <= 2, let first = parts.first.flatMap({ Int($0) }), first >= 0 else { return nil }
        let last = parts.count == 2 ? Int(parts[1]) : first
        guard let last, last >= first else { return nil }
        self.file = file
        self.firstLine = first
        self.lastLine = last
    }
}

enum ReviewDeadline {
    static func isLate(submitted: Date?, due: Date?, individual: Date?) -> Bool? {
        guard let submitted, let deadline = individual ?? due else { return nil }
        return submitted > deadline
    }
}

struct ReviewMessagePreview {
    let full: String
    let collapsed: String
    var isTruncated: Bool { full != collapsed }

    init(_ message: String) {
        full = message
        let firstLines = message.components(separatedBy: "\n").prefix(6).joined(separator: "\n")
        let prefix = String(firstLines.prefix(400))
        collapsed = prefix == message ? message : prefix + "…"
    }
}
