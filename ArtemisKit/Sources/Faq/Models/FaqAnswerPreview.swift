import ArtemisMarkdown
import Foundation

/// Turns the markdown of an FAQ answer into a few lines of plain text for the list.
///
/// The list used to render the full markdown and hide the overflow behind a blurred gradient. That drew the fade
/// on every row, short answers included, and rendered a whole document per row. A text preview needs neither.
enum FaqAnswerPreview {
    static func text(from markdown: String) -> String {
        // FAQ answers written in the web client contain `<br>` for line breaks. The markdown parser keeps it as
        // text, and the detail view renders it as a line break.
        let htmlLineBreak = #/<br\s*/?>/#.ignoresCase()
        return markdown.notificationPreviewText()
            .replacing(htmlLineBreak, with: "\n")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
