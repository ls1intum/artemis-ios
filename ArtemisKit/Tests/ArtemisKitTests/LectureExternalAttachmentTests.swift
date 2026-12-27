import Foundation
import XCTest
@testable import CourseView

/// An attachment can be a link to another server. It opens in the browser, so no request with the login goes there.
final class LectureExternalAttachmentTests: XCTestCase {
    private let origin = URL(string: "https://artemis.example.org")!

    func testLinkToAnotherServerIsExternal() {
        XCTAssertEqual(LectureMediaSource.externalLink("https://slides.example.com/a.pdf", origin: origin)?.absoluteString,
                       "https://slides.example.com/a.pdf")
        XCTAssertEqual(LectureMediaSource.externalLink("//slides.example.com/a.pdf", origin: origin)?.absoluteString,
                       "https://slides.example.com/a.pdf")
    }

    func testFileOfTheServerIsNotExternal() {
        XCTAssertNil(LectureMediaSource.externalLink("attachments/lecture/2/a.pdf", origin: origin))
        XCTAssertNil(LectureMediaSource.externalLink("/api/core/files/attachments/lecture/2/a.pdf", origin: origin))
        XCTAssertNil(LectureMediaSource.externalLink("https://artemis.example.org/api/core/files/a.pdf", origin: origin))
    }

    func testLinkThatABrowserMustNotOpenIsNotOffered() {
        XCTAssertNil(LectureMediaSource.externalLink("javascript:alert(1)", origin: origin))
        XCTAssertNil(LectureMediaSource.externalLink("file:///etc/hosts", origin: origin))
        XCTAssertNil(LectureMediaSource.externalLink("https://name:fake@slides.example.com/a.pdf", origin: origin))
    }
}
