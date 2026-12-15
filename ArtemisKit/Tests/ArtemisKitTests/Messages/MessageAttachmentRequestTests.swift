import XCTest
@testable import Messages

final class MessageAttachmentRequestTests: XCTestCase {
    private let baseURL = URL(string: "https://artemis.example.org")!

    private func resourceName(_ link: String) -> String? {
        MessagesServiceImpl.attachmentResourceName(for: URL(string: link)!, baseURL: baseURL)
    }

    func testFileOfTheSignedInServerKeepsItsPathAndQuery() {
        XCTAssertEqual(
            resourceName("https://artemis.example.org/api/core/files/attachment/a%20b.pdf?download=true"),
            "/api/core/files/attachment/a%20b.pdf?download=true"
        )
        XCTAssertEqual(
            resourceName("https://ARTEMIS.example.org/api/core/files/attachment/a.pdf"),
            "/api/core/files/attachment/a.pdf"
        )
    }

    func testOtherHostsSchemesPortsAndCredentialsAreRejected() {
        XCTAssertNil(resourceName("https://evil.example.com/api/core/files/a.pdf"))
        XCTAssertNil(resourceName("http://artemis.example.org/api/core/files/a.pdf"))
        XCTAssertNil(resourceName("https://artemis.example.org:8443/api/core/files/a.pdf"))
        XCTAssertNil(resourceName("https://artemis.example.org@evil.example.com/api/core/files/a.pdf"))
        XCTAssertNil(resourceName("https://user:secret@artemis.example.org/api/core/files/a.pdf"))
    }

    func testPathsThatLeaveTheFilesEndpointAreRejected() {
        XCTAssertNil(resourceName("https://artemis.example.org//evil.example.com/api/core/files/a.pdf"))
        XCTAssertNil(resourceName("https://artemis.example.org/api/core/account"))
        XCTAssertNil(resourceName("https://artemis.example.org/api/core/files"))
        XCTAssertNil(resourceName("https://artemis.example.org/api/core/files/../account"))
        XCTAssertNil(resourceName("https://artemis.example.org/api/core/files/%2e%2e/account"))
        XCTAssertNil(resourceName("https://artemis.example.org/api/core/files/./a.pdf"))
    }

    func testResultNeverResolvesToAnotherHost() throws {
        let name = try XCTUnwrap(resourceName("https://artemis.example.org/api/core/files/a.pdf"))

        let resolved = try XCTUnwrap(URL(string: name, relativeTo: baseURL)?.absoluteURL)

        XCTAssertEqual(resolved.host(), baseURL.host())
        XCTAssertEqual(resolved.path(), "/api/core/files/a.pdf")
    }
}
