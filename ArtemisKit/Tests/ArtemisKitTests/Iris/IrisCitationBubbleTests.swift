import ArtemisMarkdown
import SwiftUI
import XCTest

@MainActor
final class IrisCitationBubbleTests: XCTestCase {
    func testCitationCreatesAnAccessibleInlineButtonWithALongPressSummary() async throws {
        let url = try XCTUnwrap(URL(string: "iris-source://reference/0"))
        var opened = false
        let other = MarkdownInlineAction(title: "Second source", systemImage: "play.fill", summary: "More details.",
                                         summaryActionTitle: "Show source summary", open: nil)
        let group = MarkdownInlineAction.Group(additionalActions: [other], badge: "+1", previousTitle: "Previous source",
                                               nextTitle: "Next source", openTitle: "Open source")
        let longSummary = String(repeating: "Choose a goal for the project. ", count: 100)
        let action = MarkdownInlineAction(title: "Project", systemImage: "doc.text", summary: longSummary,
                                          summaryActionTitle: "Show source summary", open: { opened = true }, group: group)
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
        let button = try XCTUnwrap(find(UIButton.self, in: textView) { $0.accessibilityLabel == "Project +1" })

        XCTAssertEqual(button.configuration?.attributedTitle.map { String($0.characters) }, "Project")
        let background = try XCTUnwrap(button.configuration?.background.customView)
        let badge = try XCTUnwrap(find(UILabel.self, in: background) { $0.text == "+1" })
        XCTAssertTrue(background.accessibilityElementsHidden)
        XCTAssertTrue(background.bounds.contains(badge.frame))
        XCTAssertGreaterThan(badge.bounds.width, 0)
        XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
        let bodyFont = try XCTUnwrap(textView.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        XCTAssertLessThanOrEqual(button.bounds.height, ceil(bodyFont.lineHeight))
        let longPress = try XCTUnwrap(button.gestureRecognizers?.compactMap { $0 as? UILongPressGestureRecognizer }.first)
        let textSelection = UILongPressGestureRecognizer()
        textView.addGestureRecognizer(textSelection)
        XCTAssertEqual(longPress.delegate?.gestureRecognizer?(longPress, shouldBeRequiredToFailBy: textSelection), true)
        XCTAssertEqual(longPress.delegate?.gestureRecognizer?(longPress, shouldBeRequiredToFailBy: textView.panGestureRecognizer), false)
        let showSummary = try XCTUnwrap(button.accessibilityCustomActions?.first)
        button.sendActions(for: .touchUpInside)
        XCTAssertTrue(opened)

        XCTAssertEqual(showSummary.actionHandler?(showSummary), true)
        let popover = try XCTUnwrap(host.presentedViewController)
        XCTAssertEqual(popover.modalPresentationStyle, .popover)
        if let transition = popover.transitionCoordinator {
            await withCheckedContinuation { continuation in
                if !transition.animate(alongsideTransition: nil, completion: { _ in continuation.resume() }) {
                    continuation.resume()
                }
            }
        }
        popover.view.layoutIfNeeded()
        let scrollView = try XCTUnwrap(find(UIScrollView.self, in: popover.view) { $0.contentSize.height > $0.bounds.height })
        XCTAssertTrue(scrollView.isScrollEnabled)
        host.dismiss(animated: false)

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
