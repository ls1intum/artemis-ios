import SwiftUI
import UIKit

/// UIKit keeps native selection, IME composition and undo while the document stores wire Markdown.
struct MessageRichTextEditor: UIViewRepresentable {
    var document: MessageEditorDocument
    var placeholder: String
    @Binding var isFocused: Bool
    var showsCompletions = false
    var extraHeight: CGFloat = 0
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MessageComposerTextView {
        let view = MessageComposerTextView()
        view.document = document
        view.isEditable = !document.hasUnsupportedContent
        view.backgroundColor = .clear
        view.keyboardDismissMode = .interactive
        view.textContainerInset = UIEdgeInsets(top: 12, left: 4, bottom: 12, right: 4)
        view.adjustsFontForContentSizeCategory = true
        view.allowsEditingTextAttributes = false
        view.accessibilityIdentifier = "message-rich-text-editor"
        view.accessibilityLabel = placeholder
        view.font = .preferredFont(forTextStyle: .body)
        view.attributedText = document.content
        view.selectedRange = document.selection
        view.typingAttributes = document.typingAttributes
        view.updateTypingTraits(for: document)
        view.delegate = context.coordinator
        context.coordinator.textView = view
        document.applyEdit = { [weak coordinator = context.coordinator] value, range in coordinator?.apply(value, selection: range) }
        document.applyTypingAttributes = { [weak coordinator = context.coordinator] in coordinator?.refreshTypingAttributes() }
        document.applyLoad = { [weak coordinator = context.coordinator] in coordinator?.reload() }
        return view
    }

    func updateUIView(_ view: MessageComposerTextView, context: Context) {
        context.coordinator.applying = true
        defer { context.coordinator.applying = false }
        if view.document !== document {
            // End the old composition before rebinding; its delegate callbacks must
            // not publish pending text into either document during this update.
            view.unmarkText()
            // Native edits and coordinator undo closures belong to the old document.
            // Equal replacement content skips the attributedText setter below.
            view.undoManager?.removeAllActions()
            view.document?.applyEdit = nil
            view.document?.applyTypingAttributes = nil
            view.document?.applyLoad = nil
            view.document = document
            document.applyEdit = { [weak coordinator = context.coordinator] value, range in coordinator?.apply(value, selection: range) }
            document.applyTypingAttributes = { [weak coordinator = context.coordinator] in coordinator?.refreshTypingAttributes() }
            document.applyLoad = { [weak coordinator = context.coordinator] in coordinator?.reload() }
        }
        context.coordinator.parent = self
        guard view.markedTextRange == nil else { return }
        view.isEditable = !document.hasUnsupportedContent
        if !view.attributedText.isEqual(to: document.content) {
            view.attributedText = document.content
            view.invalidateIntrinsicContentSize()
        }
        if view.selectedRange != document.selection { view.selectedRange = document.selection }
        view.typingAttributes = document.typingAttributes
        view.updateTypingTraits(for: document)
        view.accessibilityLabel = placeholder
        if (isFocused && !document.hasUnsupportedContent) != view.isFirstResponder {
            context.coordinator.scheduleFocusSync()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MessageComposerTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 300
        let measured = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let compact = verticalSizeClass == .compact
        let maximum: CGFloat = showsCompletions ? (compact ? 44 : 80) : (compact ? 80 : 160)
        let desired = min(maximum, max(44, measured.height)) + max(0, extraHeight)
        // Report a shrinkable minimum to VStack, then respect its keyboard/sheet height budget.
        let available = proposal.height.flatMap { $0 == 0 ? 44 : $0 > 0 && $0.isFinite ? $0 : nil } ?? desired
        return CGSize(width: width, height: min(available, desired))
    }

    static func dismantleUIView(_ uiView: MessageComposerTextView, coordinator: Coordinator) {
        uiView.delegate = nil
        // A focus change that is still queued must not reach an editor that SwiftUI has removed.
        coordinator.focusSync?.cancel()
        coordinator.textView = nil
        uiView.document?.applyEdit = nil
        uiView.document?.applyTypingAttributes = nil
        uiView.document?.applyLoad = nil
        uiView.document = nil
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MessageRichTextEditor
        weak var textView: MessageComposerTextView?
        var applying = false
        /// The queued focus change, so that several updates before it runs cause a single change.
        private(set) var focusSync: Task<Void, Never>?

        init(_ parent: MessageRichTextEditor) { self.parent = parent }

        /// Changing the first responder inside `updateUIView` makes the hosting view read its responder
        /// node from the SwiftUI graph that is still running this update. AttributeGraph treats that as a
        /// cycle and never finishes, so the change waits for the update to end.
        func scheduleFocusSync() {
            guard focusSync == nil else { return }
            focusSync = Task { [weak self] in
                guard let self else { return }
                focusSync = nil
                guard !Task.isCancelled else { return }
                syncFocus()
            }
        }

        private func syncFocus() {
            guard let view = textView else { return }
            let wasApplying = applying
            applying = true
            defer { applying = wasApplying }
            let wantsFocus = parent.isFocused && !parent.document.hasUnsupportedContent
            if wantsFocus && !view.isFirstResponder {
                view.becomeFirstResponder()
            } else if !wantsFocus && view.isFirstResponder {
                view.resignFirstResponder()
            }
        }

        func refreshTypingAttributes() {
            guard let view = textView, view.markedTextRange == nil else { return }
            let wasApplying = applying
            applying = true
            view.typingAttributes = parent.document.typingAttributes
            view.updateTypingTraits(for: parent.document)
            applying = wasApplying
        }

        /// Replaces the whole text view state after `MessageEditorDocument.load(_:)`, e.g. clearing
        /// the composer after a send. Unlike `apply`, this is not an undoable edit.
        func reload() {
            guard let view = textView, let document = view.document else { return }
            let wasApplying = applying
            applying = true
            defer { applying = wasApplying }
            // Discard any in-flight composition (dictation, IME) so it can't be committed
            // back into the freshly loaded document.
            view.unmarkText()
            // The previous content must not be restorable via undo.
            view.undoManager?.removeAllActions()
            view.isEditable = !document.hasUnsupportedContent
            view.attributedText = document.content
            view.selectedRange = document.selection
            view.typingAttributes = document.typingAttributes
            view.updateTypingTraits(for: document)
            view.invalidateIntrinsicContentSize()
        }

        func apply(_ value: NSAttributedString, selection: NSRange, typingStyle: MessageEditorStyle? = nil) {
            guard !parent.document.hasUnsupportedContent, let view = textView, view.markedTextRange == nil else { return }
            let old = NSAttributedString(attributedString: view.attributedText)
            let oldSelection = view.selectedRange
            let oldTypingStyle = MessageEditorDocument.style(view.typingAttributes)
            view.undoManager?.registerUndo(withTarget: self) { target in
                target.apply(old, selection: oldSelection, typingStyle: oldTypingStyle)
            }
            if let typingStyle { parent.document.typingStyle = typingStyle }
            applying = true
            view.textStorage.setAttributedString(value)
            view.selectedRange = selection
            parent.document.accept(value, selection: selection)
            view.typingAttributes = parent.document.typingAttributes
            view.updateTypingTraits(for: parent.document)
            view.invalidateIntrinsicContentSize()
            applying = false
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !applying, textView.markedTextRange == nil else { return }
            parent.document.accept(textView.attributedText, selection: textView.selectedRange)
            textView.typingAttributes = parent.document.typingAttributes
            textView.invalidateIntrinsicContentSize()
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !applying, textView.markedTextRange == nil else { return }
            let moved = parent.document.selection != textView.selectedRange
            // UIKit can advance the caret before textViewDidChange. Derive the next typing
            // attributes from the new content rather than an out-of-bounds old selection.
            let edited = !parent.document.content.isEqual(to: textView.attributedText)
            if edited {
                parent.document.accept(textView.attributedText, selection: textView.selectedRange)
            } else {
                parent.document.selection = textView.selectedRange
            }
            if textView.selectedRange.length == 0 {
                if moved && !edited, textView.attributedText.length > 0 {
                    let caret = textView.selectedRange.location
                    let paragraph = (textView.attributedText.string as NSString).paragraphRange(for: textView.selectedRange)
                    let index = caret == paragraph.location ? caret : caret - 1
                    parent.document.typingStyle = index < textView.attributedText.length
                        ? MessageEditorDocument.style(textView.attributedText.attributes(at: index, effectiveRange: nil)) : []
                }
                // Preserve an explicitly selected typing style across native attribute normalization,
                // while never continuing reference/link attributes beyond an atom.
                textView.typingAttributes = parent.document.typingAttributes
            }
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            guard !applying, !parent.isFocused else { return }
            parent.isFocused = true
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            guard !applying, parent.isFocused else { return }
            parent.isFocused = false
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard !parent.document.hasUnsupportedContent else { return false }
            guard textView.markedTextRange == nil else { return true }
            if text.isEmpty, let atom = parent.document.atomicSelectionForDeletion(range) {
                textView.selectedRange = atom
                parent.document.selection = atom
                return false
            }
            return !parent.document.handleReplacement(in: range, text: text)
        }
    }
}

/// Clipboard data is deliberately Markdown, so references survive copying without replacement glyphs.
final class MessageComposerTextView: UITextView {
    private static let markdownPasteboardType = "de.tum.cit.aet.artemis.message-markdown"
    weak var document: MessageEditorDocument?

    override init(frame: CGRect = .zero, textContainer: NSTextContainer? = nil) {
        if let textContainer {
            super.init(frame: frame, textContainer: textContainer)
        } else {
            let storage = NSTextStorage()
            let layout = MessageComposerLayoutManager()
            let container = NSTextContainer(size: .zero)
            container.widthTracksTextView = true
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
            super.init(frame: frame, textContainer: container)
        }
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    override func insertText(_ text: String) {
        // UIKeyInput insertion is also used by keyboards and dictation. It does not always
        // traverse shouldChangeTextIn, so structural edits must be handled here as well.
        if markedTextRange == nil, let document, !document.hasUnsupportedContent {
            document.selection = selectedRange
            if document.handleReplacement(in: selectedRange, text: text) { return }
        }
        super.insertText(text)
    }

    func updateTypingTraits(for document: MessageEditorDocument) {
        let code = document.activeBlockStyle == .codeBlock || document.typingStyle.contains(.code)
        let correction: UITextAutocorrectionType = code ? .no : .default
        guard autocorrectionType != correction else { return }
        autocorrectionType = correction
        autocapitalizationType = code ? .none : .sentences
        spellCheckingType = code ? .no : .default
        smartQuotesType = code ? .no : .default
        smartDashesType = code ? .no : .default
        smartInsertDeleteType = code ? .no : .default
        if isFirstResponder { reloadInputViews() }
    }

    override var keyCommands: [UIKeyCommand]? {
        let undo = UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoComposer))
        let redo = UIKeyCommand(input: "z", modifierFlags: [.command, .shift], action: #selector(redoComposer))
        undo.wantsPriorityOverSystemBehavior = true
        redo.wantsPriorityOverSystemBehavior = true
        let inherited = (super.keyCommands ?? []).filter { !($0.input?.lowercased() == "z" && $0.modifierFlags.contains(.command)) }
        return inherited + [
            undo, redo,
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(dismissComposer))
        ]
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(undoComposer) { return undoManager?.canUndo == true }
        if action == #selector(redoComposer) { return undoManager?.canRedo == true }
        return super.canPerformAction(action, withSender: sender)
    }

    @objc
    private func undoComposer(_ sender: UIKeyCommand) { undoManager?.undo() }

    @objc
    private func redoComposer(_ sender: UIKeyCommand) { undoManager?.redo() }

    @objc
    private func dismissComposer() { resignFirstResponder() }

    override func copy(_ sender: Any?) {
        guard let document, selectedRange.length > 0 else { return }
        UIPasteboard.general.setItems([[
            "public.utf8-plain-text": document.plainText(in: selectedRange),
            Self.markdownPasteboardType: Data(document.markdown(in: selectedRange).utf8)
        ]])
    }

    override func cut(_ sender: Any?) {
        copy(sender)
        replaceSelectedWithPlainText("")
    }

    override func paste(_ sender: Any?) {
        if let data = UIPasteboard.general.data(forPasteboardType: Self.markdownPasteboardType),
           let value = String(bytes: data, encoding: .utf8) {
            document?.insertMarkup(value)
        } else if let value = UIPasteboard.general.string {
            document?.insertMarkup(value)
        }
    }

    private func replaceSelectedWithPlainText(_ value: String) {
        // Native insertion preserves UIKit undo and never imports foreign attachment objects.
        insertText(value)
    }
}
