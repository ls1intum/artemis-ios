import Foundation

/// Turns the markdown of an FAQ answer into one plain line of text for the list.
///
/// The list used to render the full markdown and hide the overflow behind a blurred gradient. That drew the fade
/// on every row, short answers included, and rendered a whole document per row. A text preview needs neither.
enum FaqAnswerPreview {
    static func text(from markdown: String) -> String {
        let attributed: AttributedString
        do {
            attributed = try AttributedString(markdown: markdown, options: .init(interpretedSyntax: .full))
        } catch {
            // Markdown that does not parse is still better shown as written than not at all.
            return markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var preview = ""
        var previousIntent: PresentationIntent?
        for run in attributed.runs where run.imageURL == nil {
            // Without a separator the last word of one paragraph would run into the first of the next.
            if !preview.isEmpty, run.presentationIntent != previousIntent {
                preview += " "
            }
            preview += String(attributed[run.range].characters)
            previousIntent = run.presentationIntent
        }
        // Collapsing also joins soft line breaks and the gap an omitted image leaves behind.
        return preview.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
