import XCTest
@testable import Faq

/// The FAQ list shows the answer as a short plain-text preview, so the markup of the answer must not leak into it.
final class FaqAnswerPreviewTests: XCTestCase {
    func testInlineMarkupIsRemoved() {
        XCTAssertEqual(
            FaqAnswerPreview.text(from: "You need **Java 25** and `gradle`, see [the docs](https://example.com)."),
            "You need Java 25 and gradle, see the docs."
        )
    }

    func testParagraphsAreSeparatedBySpace() {
        XCTAssertEqual(FaqAnswerPreview.text(from: "First paragraph.\n\nSecond paragraph."),
                       "First paragraph. Second paragraph.")
    }

    func testListItemsAreSeparatedBySpace() {
        XCTAssertEqual(FaqAnswerPreview.text(from: "- one\n- two\n- three"), "one two three")
    }

    func testImagesAreLeftOut() {
        XCTAssertEqual(FaqAnswerPreview.text(from: "Before ![diagram](https://example.com/a.png) after"),
                       "Before after")
    }

    func testEmptyAnswerGivesEmptyPreview() {
        XCTAssertEqual(FaqAnswerPreview.text(from: ""), "")
    }
}
