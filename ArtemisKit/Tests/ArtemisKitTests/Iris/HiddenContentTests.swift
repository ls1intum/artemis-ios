import SwiftUI
import XCTest
@testable import Iris

/// The button to the latest message is only offered while content is hidden below the visible area. The space that is
/// reserved below a short answer is not content.
@MainActor
final class HiddenContentTests: XCTestCase {
    @Observable
    fileprivate final class Model {
        var contentHeight: CGFloat
        var isHidden: Bool?

        init(contentHeight: CGFloat) {
            self.contentHeight = contentHeight
        }
    }

    /// Like an active turn that starts at the top of the screen, with a screenful reserved for the answer.
    private struct Chat: View {
        let model: Model

        var body: some View {
            ScrollView {
                Color.clear
                    .frame(height: model.contentHeight)
                    .onHiddenContentBelow { model.isHidden = $0 }
                    .frame(minHeight: 1000, alignment: .top)
            }
        }
    }

    private func host(_ model: Model) throws {
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 700))
        window.rootViewController = UIHostingController(rootView: Chat(model: model))
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    func testReservedSpaceBelowAShortAnswerIsNotHiddenContent() async throws {
        let model = Model(contentHeight: 200)
        try host(model)

        try await waitUntil("the content is measured") { model.isHidden != nil }
        XCTAssertFalse(try XCTUnwrap(model.isHidden))
    }

    func testALongAnswerIsHiddenContent() async throws {
        let model = Model(contentHeight: 2000)
        try host(model)

        try await waitUntil("the end of the answer is hidden") { model.isHidden == true }
    }

    func testAnAnswerThatGrowsBeyondTheScreenBecomesHiddenContent() async throws {
        let model = Model(contentHeight: 200)
        try host(model)
        try await waitUntil("the short answer is measured") { model.isHidden == false }

        // Stays below the reserved height, so the size of the scrolled content does not change.
        model.contentHeight = 950

        try await waitUntil("the end of the answer is hidden") { model.isHidden == true }
    }

    private func waitUntil(_ description: String,
                           file: StaticString = #filePath,
                           line: UInt = #line,
                           condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting until \(description)", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
