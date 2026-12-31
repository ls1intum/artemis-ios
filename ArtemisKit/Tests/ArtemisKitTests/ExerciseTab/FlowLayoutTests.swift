import SwiftUI
import XCTest
@testable import CourseView

/// Entries that are wider than the screen, for example with a large text size, stay inside it.
@MainActor
final class FlowLayoutTests: XCTestCase {
    private func size(isCentered: Bool, words: Int) -> CGSize {
        let layout = FlowLayout(spacing: 8, isCentered: isCentered) {
            Text(verbatim: "Lorem")
            Text(verbatim: Array(repeating: "Lorem", count: words).joined(separator: " "))
        }
        return UIHostingController(rootView: layout).sizeThatFits(in: CGSize(width: 200, height: CGFloat.infinity))
    }

    func testAWideEntryWrapsInsteadOfLeavingTheContainer() {
        for isCentered in [true, false] {
            let wide = size(isCentered: isCentered, words: 40)

            XCTAssertLessThanOrEqual(wide.width, 200)
            XCTAssertGreaterThan(wide.height, 2 * size(isCentered: isCentered, words: 2).height)
        }
    }
}
