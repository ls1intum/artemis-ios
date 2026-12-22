import Foundation
import Navigation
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

    func testMarkerMissingAFieldIsReadLikeTheWebClient() throws {
        let result = IrisCitation.render("[cite:L:42:1::Project:Choose a goal.:va5]") { _ in "Source" }
        let citation = try XCTUnwrap(result.citations.values.first?.first)

        XCTAssertEqual(citation.kind, .video)
        XCTAssertEqual(citation.title, "Choose a goal.")
        XCTAssertEqual(citation.summary, "va5")
        XCTAssertFalse(citation.isPinned)
    }

    func testAnyIdentifierGetsABubbleButTooFewFieldsStayText() throws {
        let result = IrisCitation.render("[cite:L:unit-a:1:::Project:Intro] and [cite:L:42:1::Project]") { _ in "Source" }

        XCTAssertEqual(result.citations.values.first?.first?.entityId, "unit-a")
        XCTAssertNil(result.citations.values.first?.first?.target(verifiedAttachmentVersion: nil).unitId)
        XCTAssertTrue(result.markdown.hasSuffix(" and [cite:L:42:1::Project]"))
    }

    func testOnlyAPageOrAStartTimeCanBeOpened() throws {
        let result = IrisCitation.render("[cite:L:42::::Project:Intro] text [cite:L:43:::20:Video:Intro] text [cite:L:44::5::Video:Intro]") { _ in "Source" }
        let citations = result.citations.values.flatMap { $0 }
        let source = try XCTUnwrap(citations.first { $0.entityId == "42" })
        let endOnly = try XCTUnwrap(citations.first { $0.entityId == "43" })
        let started = try XCTUnwrap(citations.first { $0.entityId == "44" })

        XCTAssertEqual(source.kind, .source)
        XCTAssertFalse(source.hasPosition)
        XCTAssertEqual(endOnly.kind, .video)
        XCTAssertFalse(endOnly.hasPosition)
        XCTAssertTrue(started.hasPosition)
    }

    func testFaqCitationNeverOpensLikeTheWebClient() throws {
        let result = IrisCitation.render("[cite:F:42:1::::Answer] text [cite:L:42:1:::Project:Intro]") { _ in "Source" }
        let citations = result.citations.values.flatMap { $0 }
        let faq = try XCTUnwrap(citations.first { $0.kind == .faq })
        let slide = try XCTUnwrap(citations.first { $0.kind == .slide })
        let metadata = [42: IrisCitationMetaDTO(entityId: 42, lectureTitle: "Lecture", lectureUnitTitle: "Unit", lectureId: 7, courseId: 1)]

        XCTAssertTrue(faq.hasPosition)
        XCTAssertNil(faq.lectureMetadata(in: metadata))
        XCTAssertEqual(slide.lectureMetadata(in: metadata)?.lectureId, 7)
    }

    func testCopiedTextDropsMarkers() {
        XCTAssertEqual(IrisCitation.removingMarkers(from: "Read this.[cite:L:42:1:::Project:Intro:va5] [cite:F:18:::::Answer]\n"), "Read this.")
        XCTAssertEqual(IrisCitation.removingMarkers(from: "Alpha[cite:L:1:1:::A:S] [cite:L:2:1:::B:S]beta"), "Alpha beta")
        XCTAssertEqual(IrisCitation.removingMarkers(from: "First.[cite:L:1:1:::A:S]\n[cite:L:2:1:::B:S]Second."), "First.\nSecond.")
    }

    func testVideoTakesPriorityOverCompanionSlideAndFaqUsesItsOwnSymbol() throws {
        let result = IrisCitation.render("[cite:L:42:2:0:20:Video:Intro:vt5] [cite:F:18:::::Answer]") { _ in "FAQ" }
        let video = try XCTUnwrap(result.citations.values.flatMap { $0 }.first { $0.entityId == "42" })
        let faq = try XCTUnwrap(result.citations.values.flatMap { $0 }.first { $0.entityId == "18" })

        XCTAssertEqual(video.kind, .video)
        XCTAssertEqual(video.target(verifiedAttachmentVersion: nil).preferredMedia, .video)
        XCTAssertNil(video.target(verifiedAttachmentVersion: nil).page)
        XCTAssertEqual(faq.kind, .faq)
        XCTAssertEqual(result.citations.count, 1)
        XCTAssertEqual(result.citations.values.first?.map(\.entityId), ["42", "18"])
        XCTAssertEqual(result.markdown, "[Video](iris-source://reference/0)")
    }

    func testCitationGroupsDoNotCrossTextOrLineBreaks() {
        let marker = "[cite:L:42:3:::Project:Intro]"
        let result = IrisCitation.render("\(marker) \(marker) and \(marker)\n\(marker)\n\n\(marker)") { _ in "Source" }

        XCTAssertEqual(result.citations.values.map(\.count).sorted(), [1, 1, 1, 2])
        XCTAssertEqual(result.markdown, "[Project](iris-source://reference/0) and [Project](iris-source://reference/1)\n"
                       + "[Project](iris-source://reference/2)\n\n[Project](iris-source://reference/3)")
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
