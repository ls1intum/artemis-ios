import SharedModels
import XCTest
@testable import CourseView

final class AttachmentUnitPresentationTests: XCTestCase {
    private let video = "https://example.org/video.mp4"
    private let attachment = #""attachment":{"id":7,"link":"slides.pdf"}"#

    func testUnitWithVideoAndAttachmentOffersTheSlidesAboveTheVideo() throws {
        let presentation = AttachmentUnitPresentation(unit: try unit(#""videoSource":"\#(video)","# + attachment), targetsSlide: false)
        guard case .video(let slides) = presentation else { XCTFail("The video must fill the screen, got \(presentation)"); return }
        XCTAssertEqual(slides?.id, 7, "The slides button must open the attachment of the unit")
    }

    func testVideoOnlyUnitOffersNoSlides() throws {
        let presentation = AttachmentUnitPresentation(unit: try unit(#""videoSource":"\#(video)""#), targetsSlide: false)
        guard case .video(let slides) = presentation else { XCTFail("The video must fill the screen, got \(presentation)"); return }
        XCTAssertNil(slides)
    }

    func testAttachmentOnlyUnitOpensTheSlidesDirectly() throws {
        let presentation = AttachmentUnitPresentation(unit: try unit(attachment), targetsSlide: false)
        guard case .slides(let opened) = presentation else { XCTFail("The slides must fill the screen, got \(presentation)"); return }
        XCTAssertEqual(opened.id, 7)
    }

    func testRequestedSlideOpensTheSlidesInsteadOfTheVideo() throws {
        let presentation = AttachmentUnitPresentation(unit: try unit(#""videoSource":"\#(video)","# + attachment), targetsSlide: true)
        guard case .slides(let opened) = presentation else { XCTFail("The slides must fill the screen, got \(presentation)"); return }
        XCTAssertEqual(opened.id, 7)
    }

    func testUnitWithoutContentShowsTheVideoWithoutSlides() throws {
        let presentation = AttachmentUnitPresentation(unit: try unit(#""name":"Empty""#), targetsSlide: false)
        guard case .video(let slides) = presentation else { XCTFail("Expected the video presentation, got \(presentation)"); return }
        XCTAssertNil(slides)
    }

    private func unit(_ fields: String) throws -> AttachmentVideoUnit {
        try JSONDecoder().decode(AttachmentVideoUnit.self, from: Data(#"{"id":1,\#(fields)}"#.utf8))
    }
}
