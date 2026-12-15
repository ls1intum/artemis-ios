import XCTest
@testable import Messages

/// Sent messages were stored with a backslash before every underscore and ampersand, so `snake_case` could not be
/// found by search and editing on the web showed `snake\_case`. Only escapes that change the rendering remain.
final class MessageEditorEscapingTests: XCTestCase {

    private func encode(_ text: String) -> String {
        MessageEditorCodec.encode([MessageEditorSpan(text: text)])
    }

    // MARK: - Encoding

    func testIntrawordUnderscoreAndPlainAmpersandStayUnescaped() {
        XCTAssertEqual(encode("snake_case Tom & Jerry"), "snake_case Tom & Jerry")
    }

    func testUnderscoreThatCouldDelimitEmphasisIsEscaped() {
        XCTAssertEqual(encode("_a_"), #"\_a\_"#)
        XCTAssertEqual(encode("a_ b"), #"a\_ b"#)
    }

    func testCharacterReferencesAreEscaped() {
        XCTAssertEqual(encode("&amp;"), #"\&amp;"#)
        XCTAssertEqual(encode("&#38;"), #"\&#38;"#)
        XCTAssertEqual(encode("&#12345678;"), #"\&#12345678;"#)
        XCTAssertEqual(encode("&#x1234567;"), #"\&#x1234567;"#)
        XCTAssertEqual(encode("&x;"), #"\&x;"#)
    }

    func testOtherCharactersStayEscaped() {
        XCTAssertEqual(encode("a < b 5$ x|y"), #"a \< b 5\$ x\|y"#)
    }

    func testReferenceFollowedByCombiningMarkIsEscaped() {
        XCTAssertEqual(encode("&amp;\u{0301}"), "\\&amp;\u{0301}")
    }

    func testUnderscoreBetweenSymbolsIsEscaped() {
        XCTAssertEqual(encode("Ⓐ_b_Ⓓ"), #"Ⓐ\_b\_Ⓓ"#)
    }

    func testUnderscoreBetweenNonLatinLettersStaysUnescaped() {
        XCTAssertEqual(encode("ä_ö 名_前"), "ä_ö 名_前")
    }

    func testManyAmpersandsStayFast() {
        let text = String(repeating: "&", count: 20_000)
        let start = Date()
        _ = encode(text)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    // MARK: - Decoding

    func testDecodesIntrawordUnderscore() throws {
        let spans = try XCTUnwrap(MessageEditorCodec.decode("snake_case"))
        XCTAssertEqual(spans.map(\.text).joined(), "snake_case")
    }

    func testLegacyEscapedSourceStillDecodes() throws {
        let spans = try XCTUnwrap(MessageEditorCodec.decode(#"snake\_case Tom \& Jerry"#))
        XCTAssertEqual(spans.map(\.text).joined(), "snake_case Tom & Jerry")
    }

    func testAmpersandsThatAreNoReferenceStayLiteral() throws {
        for source in ["&#", "&#notes", "&#xno;", "&123;", "Tom & Jerry", "&#xＦＦ;"] {
            let spans = try XCTUnwrap(MessageEditorCodec.decode(source), source)
            XCTAssertEqual(spans.map(\.text).joined(), source, source)
        }
    }

    // MARK: - Round trips

    func testRoundTripsPlainText() {
        let spans = [MessageEditorSpan(text: "snake_case Tom & Jerry _a_ a_ b &amp; &#12345678;")]
        XCTAssertEqual(MessageEditorCodec.decode(MessageEditorCodec.encode(spans)), spans)
    }

    func testUnderscoreAtStyleBoundariesStaysEscaped() {
        let cases: [[MessageEditorSpan]] = [
            [MessageEditorSpan(text: "a"), MessageEditorSpan(text: "_b", style: .bold)],
            [MessageEditorSpan(text: "a_", style: .italic), MessageEditorSpan(text: "b")],
            [MessageEditorSpan(text: "a"), MessageEditorSpan(text: "_b", style: .underline)],
            [MessageEditorSpan(text: "a_", style: .strikethrough), MessageEditorSpan(text: "b")],
            [MessageEditorSpan(text: "a"), MessageEditorSpan(text: "_b", style: .code)],
            [MessageEditorSpan(text: "a_"), MessageEditorSpan(text: "b", style: .italic, link: "https://example.org")]
        ]
        for spans in cases {
            let encoded = MessageEditorCodec.encode(spans)
            XCTAssertTrue(encoded.contains(#"\_"#) || spans.contains { $0.style.contains(.code) }, encoded)
            XCTAssertEqual(MessageEditorCodec.decode(encoded), spans, encoded)
        }
    }

    func testSplittingIdenticalSpansDoesNotChangeEncoding() {
        let whole = [MessageEditorSpan(text: "snake_case")]
        let split = [MessageEditorSpan(text: "snake_"), MessageEditorSpan(text: "case")]
        XCTAssertEqual(MessageEditorCodec.encode(whole), MessageEditorCodec.encode(split))
    }
}
