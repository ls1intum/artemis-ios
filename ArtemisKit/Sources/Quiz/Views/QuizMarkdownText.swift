import ArtemisMarkdown
import SwiftUI

/// Quiz content is rendered as inline markdown, and as a full markdown document if it contains a code block.
struct QuizMarkdownText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        if text.contains("```") {
            ArtemisMarkdownView(string: text)
        } else {
            Text(LocalizedStringKey(text))
        }
    }
}
