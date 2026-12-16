import SwiftUI
import UIKit
import XCTest
@testable import Messages

extension MessageRichTextEditorTests {
    func testFocusChangesWaitForTheSwiftUIUpdateToEnd() async throws {
        let document = MessageEditorDocument()
        let previousKeyWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let (host, window) = try await hostRebindingEditor(document)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previousKeyWindow?.makeKeyAndVisible()
        }
        let editor = try XCTUnwrap(findEditor(in: host.view))
        let coordinator = try XCTUnwrap(editor.delegate as? MessageRichTextEditor.Coordinator)
        XCTAssertFalse(editor.isFirstResponder)

        for focused in [true, false] {
            host.rootView = RebindingEditorHarness(document: document, isFocused: focused)
            _ = host.sizeThatFits(in: CGSize(width: 390, height: 600))
            host.view.layoutIfNeeded()
            XCTAssertNotEqual(editor.isFirstResponder, focused, "Changing the first responder during the SwiftUI update hangs the app")
            await coordinator.focusSync?.value
            XCTAssertEqual(editor.isFirstResponder, focused, "The focus change must still happen once the update has ended")
        }
    }

    func testFocusToggledTwiceBeforeTheChangeRunsEndsInTheLatestState() async throws {
        var focus = false
        var writes = 0
        let (coordinator, view, restore) = try makeWindowedEditor(isFocused: Binding(get: { focus }, set: { focus = $0; writes += 1 }))
        defer { restore() }

        focus = true
        coordinator.scheduleFocusSync()
        focus = false
        coordinator.scheduleFocusSync()
        await coordinator.focusSync?.value

        XCTAssertFalse(view.isFirstResponder)
        XCTAssertEqual(writes, 0, "Applying the requested focus must not write the SwiftUI binding back")
    }

    func testQueuedFocusChangeDoesNotReachADismantledEditor() async throws {
        let (coordinator, view, restore) = try makeWindowedEditor(isFocused: .constant(true))
        defer { restore() }

        coordinator.scheduleFocusSync()
        let queued = coordinator.focusSync
        MessageRichTextEditor.dismantleUIView(view, coordinator: coordinator)
        await queued?.value

        XCTAssertFalse(view.isFirstResponder)
    }

    func testUnsupportedContentRemovesFocusWithoutWritingTheBinding() async throws {
        var writes = 0
        let document = MessageEditorDocument()
        document.load("<div>legacy</div>")
        XCTAssertTrue(document.hasUnsupportedContent)
        let (coordinator, view, restore) = try makeWindowedEditor(
            isFocused: Binding(get: { true }, set: { _ in writes += 1 }), document: document)
        defer { restore() }
        XCTAssertTrue(view.becomeFirstResponder())

        coordinator.scheduleFocusSync()
        await coordinator.focusSync?.value

        XCTAssertFalse(view.isFirstResponder)
        XCTAssertEqual(writes, 0, "Removing the focus for unsupported content must not write the SwiftUI binding")
    }

    private func makeWindowedEditor(isFocused: Binding<Bool>, document: MessageEditorDocument = MessageEditorDocument()) throws
        -> (MessageRichTextEditor.Coordinator, MessageComposerTextView, () -> Void) {
        let previousKeyWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        let parent = MessageRichTextEditor(document: document, placeholder: "Message", isFocused: isFocused)
        let coordinator = parent.makeCoordinator()
        let view = MessageComposerTextView(frame: CGRect(x: 0, y: 0, width: 390, height: 44))
        view.document = document
        view.delegate = coordinator
        coordinator.textView = view
        window.addSubview(view)
        window.makeKeyAndVisible()
        return (coordinator, view, {
            view.resignFirstResponder()
            window.isHidden = true
            previousKeyWindow?.makeKeyAndVisible()
        })
    }
}
