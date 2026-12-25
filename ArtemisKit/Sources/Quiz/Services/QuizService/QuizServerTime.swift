import Foundation

/// Reads the plain text that the server answers with when it is asked for its time.
enum QuizServerTime {
    /// The server sends as many digits of the second as its clock has, for example `2026-12-25T16:39:16.416367062Z`.
    static func date(from text: String) -> Date? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The digits after the second are optional, and the strategies read either none or milliseconds.
        let milliseconds = text.replacing(#/\.(\d{1,3})\d*/#) { ".\($0.output.1)" }
        let date = try? Date(milliseconds, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true))
        // A text that is no date is reported as nil.
        return date ?? (try? Date(milliseconds, strategy: .iso8601))
    }
}
