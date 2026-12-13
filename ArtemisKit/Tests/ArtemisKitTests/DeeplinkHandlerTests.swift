import XCTest
@testable import Navigation

@MainActor
final class DeeplinkHandlerTests: XCTestCase {
    private let server = URL(string: "https://artemis.example.org")

    private func makeHandler() -> (DeeplinkHandler, NavigationController) {
        let navigation = NavigationController()
        let handler = DeeplinkHandler(serverURL: { [server] in server })
        handler.setup(navigationController: navigation)
        return (handler, navigation)
    }

    private func conversationLink(_ base: String) throws -> URL {
        try XCTUnwrap(URL(string: "\(base)/courses/3/communication?conversationId=275"))
    }

    func testLinkOfSignedInServerIsHandled() throws {
        let (handler, navigation) = makeHandler()

        XCTAssertTrue(handler.handle(url: try conversationLink("https://artemis.example.org")))
        XCTAssertNil(navigation.otherServerLink)
    }

    func testReceivedLinkOfOtherServerIsReported() throws {
        let (handler, navigation) = makeHandler()
        let link = try conversationLink("https://other.example.org")

        handler.receive(url: link)

        let reported = try XCTUnwrap(navigation.otherServerLink)
        XCTAssertEqual(reported.url, link)
        XCTAssertEqual(reported.linkHost, "other.example.org")
        XCTAssertEqual(reported.serverHost, "artemis.example.org")
        XCTAssertNil(navigation.selectedCourse)
    }

    func testInAppLinkOfOtherServerIsLeftToTheBrowser() throws {
        let (handler, navigation) = makeHandler()

        XCTAssertFalse(handler.handle(url: try conversationLink("https://other.example.org")))
        XCTAssertNil(navigation.otherServerLink, "In-app links of another server open in the browser without an alert")
    }

    func testLinkWithCredentialsIsRejected() throws {
        let (handler, navigation) = makeHandler()

        handler.receive(url: try conversationLink("https://user:secret@artemis.example.org"))

        XCTAssertFalse(handler.handle(url: try conversationLink("https://user:secret@artemis.example.org")))
        XCTAssertNil(navigation.otherServerLink)
    }

    func testLinkWithOtherPortIsRejected() throws {
        let (handler, navigation) = makeHandler()

        handler.receive(url: try conversationLink("https://artemis.example.org:8443"))

        XCTAssertFalse(handler.handle(url: try conversationLink("https://artemis.example.org:8443")))
        XCTAssertNil(navigation.otherServerLink)
    }

    func testLinkWithOtherSchemeIsRejected() throws {
        let (handler, navigation) = makeHandler()

        handler.receive(url: try conversationLink("http://artemis.example.org"))

        XCTAssertFalse(handler.handle(url: try conversationLink("http://artemis.example.org")))
        XCTAssertNil(navigation.otherServerLink)
    }

    func testRelativePathIsResolvedAgainstSignedInServer() throws {
        let path = try XCTUnwrap(URL(string: "courses/3", relativeTo: server))

        XCTAssertEqual(DeeplinkOrigin(url: path, serverURL: server), .current)
    }

    func testProtocolRelativePathOfOtherHostIsNotTheSignedInServer() throws {
        let path = try XCTUnwrap(URL(string: "//other.example.org/courses/3", relativeTo: server))

        XCTAssertEqual(DeeplinkOrigin(url: path, serverURL: server), .otherServer)
    }
}
