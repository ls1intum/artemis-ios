import UIKit

extension MessageRichTextEditor.Coordinator {
    func textView(_ textView: UITextView, editMenuForTextInRanges ranges: [NSValue],
                  suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard ranges.count == 1, let range = ranges.first?.rangeValue,
              range.location != NSNotFound, range.location >= 0,
              NSMaxRange(range) <= parent.document.content.length,
              !parent.document.hasUnsupportedContent else { return nil }
        parent.document.selection = range
        let formats: [(String, String, MessageEditorStyle)] = [
            (String(localized: .bold), "bold", .bold),
            (String(localized: .italic), "italic", .italic),
            (String(localized: .underline), "underline", .underline),
            (String(localized: .strikethrough), "strikethrough", .strikethrough),
            (String(localized: .inlineCode), "curlybraces", .code)
        ]
        let actions = formats.map { title, icon, style in
            UIAction(title: title, image: UIImage(systemName: icon),
                     attributes: parent.document.canFormatInline ? [] : .disabled,
                     state: parent.document.activeStyle.contains(style) ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.parent.document.toggle(style)
            }
        }
        let formatting = UIMenu(title: String(localized: .textFormatting), image: UIImage(systemName: "textformat"), children: actions)
        return UIMenu(children: suggestedActions + [formatting])
    }
}
