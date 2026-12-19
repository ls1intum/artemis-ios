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

    func testHtmlLineBreaksBecomeLineBreaks() {
        XCTAssertEqual(
            FaqAnswerPreview.text(from: "Already answered.<br>Same question.<br/>Answer found.<BR />Done."),
            "Already answered.\nSame question.\nAnswer found.\nDone."
        )
    }

    func testHtmlLineBreakAtEndOfLineDoesNotLeaveEmptyLines() {
        XCTAssertEqual(FaqAnswerPreview.text(from: "**First**<br>\n*Second*<br>\n\nThird"), "First\nSecond\nThird")
    }

    func testParagraphsAreSeparatedByLineBreak() {
        XCTAssertEqual(FaqAnswerPreview.text(from: "First paragraph.\n\nSecond paragraph."),
                       "First paragraph.\nSecond paragraph.")
    }

    func testListItemsKeepTheirBullets() {
        XCTAssertEqual(FaqAnswerPreview.text(from: "- one\n- two\n- three"), "• one\n• two\n• three")
    }

    func testArtemisReferencesShowTheirLabel() {
        XCTAssertEqual(FaqAnswerPreview.text(from: "Ask in [channel]general(1)[/channel] first."),
                       "Ask in #general first.")
    }

    func testImagesBecomeAPlaceholder() {
        XCTAssertEqual(FaqAnswerPreview.text(from: "Before ![diagram](https://example.com/a.png) after"),
                       "Before [image 🏞️] after")
    }

    func testEmptyAnswerGivesEmptyPreview() {
        XCTAssertEqual(FaqAnswerPreview.text(from: ""), "")
    }
}
