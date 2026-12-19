import Foundation
import XCTest
@testable import Iris

final class IrisCitationTests: XCTestCase {
    func testSlideCitationStaysInlineAndUsesOnlyVerifiedPage() throws {
        let response = "Read [cite:L:42:2:::Project:Plan: choose a goal.:va5] for details."
        let result = IrisCitation.render(response) { _ in "Source" }
        let citation = try XCTUnwrap(result.citations.values.first?.first)

        XCTAssertEqual(result.markdown, "Read [Project](iris-source://reference/0) for details.")
        XCTAssertEqual(citation.kind, .slide)
        XCTAssertEqual(citation.summary, "Plan: choose a goal.")
        XCTAssertEqual(citation.target(verifiedAttachmentVersion: 5).page, 2)
        XCTAssertNil(citation.target(verifiedAttachmentVersion: 6).page)
        XCTAssertNil(citation.target(verifiedAttachmentVersion: nil).page)
        XCTAssertEqual(citation.target(verifiedAttachmentVersion: nil).preferredMedia, .slides)
    }

    func testHistoricalSlideCitationWithMissingEndField() throws {
        let result = IrisCitation.render("[cite:L:42:1::Project:Choose a goal.:va5]") { _ in "Source" }
        let citation = try XCTUnwrap(result.citations.values.first?.first)

        XCTAssertEqual(citation.title, "Project")
        XCTAssertEqual(citation.summary, "Choose a goal.")
        XCTAssertEqual(citation.target(verifiedAttachmentVersion: 5).page, 1)
    }

    func testVideoTakesPriorityOverCompanionSlideAndFaqUsesItsOwnSymbol() throws {
        let result = IrisCitation.render("[cite:L:42:2:0:20:Video:Intro:vt5] [cite:F:18:::::Answer]") { _ in "FAQ" }
        let video = try XCTUnwrap(result.citations.values.flatMap { $0 }.first { $0.entityId == 42 })
        let faq = try XCTUnwrap(result.citations.values.flatMap { $0 }.first { $0.entityId == 18 })

        XCTAssertEqual(video.kind, .video)
        XCTAssertEqual(video.target(verifiedAttachmentVersion: nil).preferredMedia, .video)
        XCTAssertNil(video.target(verifiedAttachmentVersion: nil).page)
        XCTAssertEqual(faq.kind, .faq)
        XCTAssertEqual(result.citations.count, 1)
        XCTAssertEqual(result.citations.values.first?.map(\.entityId), [42, 18])
        XCTAssertEqual(result.markdown, "[Video](iris-source://reference/0)")
    }

    func testCitationGroupsDoNotCrossTextOrParagraphBreaks() {
        let marker = "[cite:L:42:3:::Project:Intro]"
        let result = IrisCitation.render("\(marker) \(marker) and \(marker)\n\n\(marker)") { _ in "Source" }

        XCTAssertEqual(result.citations.values.map(\.count).sorted(), [1, 1, 2])
        XCTAssertEqual(result.markdown,
                       "[Project](iris-source://reference/0) and [Project](iris-source://reference/1)\n\n[Project](iris-source://reference/2)")
    }

    func testPreservesLegacyPageAndIncompleteMarker() throws {
        let result = IrisCitation.render("[cite:L:42:3:::Project:Intro] [cite:L:43") { _ in "Source" }
        let citation = try XCTUnwrap(result.citations.values.first?.first)

        XCTAssertEqual(citation.target(verifiedAttachmentVersion: nil).page, 3)
        XCTAssertTrue(result.markdown.hasSuffix("[cite:L:43"))
    }

    func testEscapesOnlyAsciiPunctuationInTitles() {
        let result = IrisCitation.render("[cite:L:42:1:::Week 1 – *Intro*:Summary]") { _ in "Source" }

        XCTAssertEqual(result.markdown, "[Week 1 – \\*Intro\\*](iris-source://reference/0)")
    }

    func testKeepsCitationSyntaxInCodeExamples() {
        let marker = "[cite:L:42:3:::Project:Intro]"
        let source = "Read `\(marker)`, then \(marker).\n\n```\n\(marker)\n```"
        let result = IrisCitation.render(source) { _ in "Source" }

        XCTAssertEqual(result.citations.count, 1)
        XCTAssertTrue(result.markdown.hasPrefix("Read `\(marker)`, then [Project]"))
        XCTAssertTrue(result.markdown.hasSuffix("```\n\(marker)\n```"))
    }
}
