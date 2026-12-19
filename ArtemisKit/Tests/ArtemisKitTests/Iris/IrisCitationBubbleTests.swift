import ArtemisMarkdown
import SwiftUI
import XCTest

@MainActor
final class IrisCitationBubbleTests: XCTestCase {
    func testCitationCreatesAnAccessibleInlineButtonWithAContextPreview() throws {
        let url = try XCTUnwrap(URL(string: "iris-source://reference/0"))
        var opened = false
        let action = MarkdownInlineAction(title: "Project", systemImage: "doc.richtext", summary: "Choose a goal.",
                                          summaryActionTitle: "Show source summary", open: { opened = true })
        let source = "Read [Project](\(url.absoluteString)) for details."
        let host = UIHostingController(rootView: ArtemisMarkdownView(string: source, inlineActions: [url: action]))
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        host.view.layoutIfNeeded()

        let textView = try XCTUnwrap(find(UITextView.self, in: host.view) { _ in true })
        if let layout = textView.textLayoutManager { layout.ensureLayout(for: layout.documentRange) }
        textView.layoutIfNeeded()
        let button = try XCTUnwrap(find(UIButton.self, in: textView) { $0.accessibilityLabel == "Project" })

        XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
        let bodyFont = try XCTUnwrap(textView.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        XCTAssertLessThanOrEqual(button.bounds.height, ceil(bodyFont.lineHeight))
        XCTAssertTrue(button.interactions.contains { $0 is UIContextMenuInteraction })
        XCTAssertNotNil(button.accessibilityCustomActions?.first)
        button.sendActions(for: .touchUpInside)
        XCTAssertTrue(opened)

        let proposal = CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)
        let citedHeight = textView.sizeThatFits(proposal).height
        textView.attributedText = NSAttributedString(string: "Read Project for details.", attributes: [.font: bodyFont])
        XCTAssertEqual(citedHeight, textView.sizeThatFits(proposal).height, accuracy: 1)
    }

    private func find<T: UIView>(_ type: T.Type, in view: UIView, where matches: @escaping (T) -> Bool) -> T? {
        if let result = view as? T, matches(result) { return result }
        return view.subviews.lazy.compactMap { self.find(type, in: $0, where: matches) }.first
    }
}
