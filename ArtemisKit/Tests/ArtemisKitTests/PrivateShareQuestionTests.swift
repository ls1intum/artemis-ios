import SwiftUI
import UIKit
import XCTest
@testable import Navigation

/// Content of a private conversation reaches the share sheet only through the question.
@MainActor
final class PrivateShareQuestionTests: XCTestCase {
    private struct Screen: View {
        let item: URL
        @State private var question = PrivateShareQuestion<URL>()

        var body: some View {
            Color.clear
                .privateShareQuestion($question) { url in
                    ShareLink(item: url) { Text(verbatim: url.lastPathComponent) }
                }
                .onAppear { question.ask(for: item) }
        }
    }

    func testAskingKeepsTheItemAfterTheQuestionIsClosed() {
        var question = PrivateShareQuestion<String>()
        XCTAssertFalse(question.isPresented)

        question.ask(for: "Hi")
        XCTAssertTrue(question.isPresented)

        question.isPresented = false
        XCTAssertEqual(question.item, "Hi", "The share sheet opens after the dialog is closed")
    }

    func testTheQuestionOffersToShareTheItemOrToCancel() async throws {
        let item = try XCTUnwrap(URL(string: "https://example.com/notes"))
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        defer { window.isHidden = true }
        window.rootViewController = UIHostingController(rootView: Screen(item: item))
        window.makeKeyAndVisible()

        var dialog: UIAlertController?
        for _ in 0..<250 where dialog == nil {
            try await Task.sleep(for: .milliseconds(20))
            dialog = window.rootViewController?.presentedViewController as? UIAlertController
        }

        let question = try XCTUnwrap(dialog)
        XCTAssertEqual(question.title, "Share From a Private Conversation?")
        XCTAssertEqual(question.message, "Only members can see this conversation. Anyone you share this with can read it.")
        XCTAssertEqual(question.actions.map(\.title), ["notes", "Cancel"])
    }
}
