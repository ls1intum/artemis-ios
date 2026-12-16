import SwiftUI
import XCTest
@testable import Navigation

/// Links in course content can use any scheme; only web and e-mail links may leave the app.
@MainActor
final class ExternalLinkPolicyTests: XCTestCase {
    func testWebAndMailLinksAreAllowed() throws {
        for link in ["https://www.tum.de/en", "http://example.org", "HTTPS://Example.org/Path", "mailto:someone@example.org"] {
            XCTAssertTrue(ExternalLinkPolicy.allowsOpening(try XCTUnwrap(URL(string: link))), link)
        }
    }

    func testOtherSchemesAreRefused() throws {
        for link in ["foo:bar", "file:///etc/hosts", "javascript:alert(1)", "tel:+49891234", "sms:+49891234",
                     "artemis://courses/3", "mention://channel/5", "data:text/plain,hello"] {
            XCTAssertFalse(ExternalLinkPolicy.allowsOpening(try XCTUnwrap(URL(string: link))), link)
        }
    }

    func testWebLinksWithCredentialsOrWithoutHostAreRefused() throws {
        for link in ["https://user:secret@example.org", "https://artemis.example.org@evil.example.org/login", "https:///path"] {
            XCTAssertFalse(ExternalLinkPolicy.allowsOpening(try XCTUnwrap(URL(string: link))), link)
        }
    }

    func testRelativeLinkResolvedAgainstTheServerIsAllowed() throws {
        let server = try XCTUnwrap(URL(string: "https://artemis.example.org"))
        let link = try XCTUnwrap(URL(string: "/courses/3/exercises/7", relativeTo: server))

        XCTAssertTrue(ExternalLinkPolicy.allowsOpening(link))
    }

    func testRefusedLinkIsDiscardedAndReported() throws {
        var reported: [URL] = []
        let opener = ExternalLinkOpener { reported.append($0) }
        let link = try XCTUnwrap(URL(string: "foo:bar"))

        XCTAssertEqual(OpenURLResultKind(opener.open(link)), .discarded)
        XCTAssertEqual(reported, [link])
    }

    func testAllowedLinkIsHandedToTheSystem() throws {
        var reported: [URL] = []
        let opener = ExternalLinkOpener { reported.append($0) }

        XCTAssertEqual(OpenURLResultKind(opener.open(try XCTUnwrap(URL(string: "https://www.tum.de")))), .systemAction)
        XCTAssertEqual(reported, [])
    }
}
