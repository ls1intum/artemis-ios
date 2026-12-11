import XCTest
@testable import Navigation

@MainActor
final class DeeplinkHandlerTests: XCTestCase {
    private var server = URL(string: "https://artemis.example.org")

    private func makeHandler(isContentReady: Bool = true) -> (DeeplinkHandler, NavigationController) {
        let navigation = NavigationController()
        let handler = DeeplinkHandler(serverURL: { [weak self] in self?.server })
        handler.setup(navigationController: navigation)
        handler.setContentReady(isContentReady)
        return (handler, navigation)
    }

    private func conversationLink(_ base: String, conversationId: Int = 275) throws -> URL {
        try XCTUnwrap(URL(string: "\(base)/courses/3/communication?conversationId=\(conversationId)"))
    }

    private func openConversationId(_ navigation: NavigationController) -> Int64? {
        (navigation.selectedPath as? ConversationPath)?.id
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

    func testReceivedLinkIsAppliedWhenReady() throws {
        let (handler, navigation) = makeHandler()

        handler.receive(url: try conversationLink("https://artemis.example.org"))

        XCTAssertEqual(openConversationId(navigation), 275)
    }

    func testLinkBeforeContentIsReadyIsAppliedWhenItIs() throws {
        let (handler, navigation) = makeHandler(isContentReady: false)

        handler.receive(url: try conversationLink("https://artemis.example.org"))
        XCTAssertNil(navigation.selectedCourse, "Nothing is shown before the login and the setup are done")

        handler.setContentReady(true)

        XCTAssertEqual(navigation.selectedCourse?.id, 3)
        XCTAssertEqual(openConversationId(navigation), 275)
    }

    func testNotificationPathBeforeContentIsReadyIsAppliedWhenItIs() {
        let (handler, navigation) = makeHandler(isContentReady: false)

        handler.receive(path: "courses/3/communication?conversationId=275")
        handler.setContentReady(true)

        XCTAssertEqual(openConversationId(navigation), 275)
    }

    func testNewerPendingLinkReplacesOlder() throws {
        let (handler, navigation) = makeHandler(isContentReady: false)

        handler.receive(url: try conversationLink("https://artemis.example.org", conversationId: 462))
        handler.receive(url: try conversationLink("https://artemis.example.org"))
        handler.setContentReady(true)

        XCTAssertEqual(openConversationId(navigation), 275)
    }

    func testLinksWhileReadyAreAppliedInArrivalOrder() throws {
        let (handler, navigation) = makeHandler()

        handler.receive(url: try conversationLink("https://artemis.example.org", conversationId: 462))
        handler.receive(url: try conversationLink("https://artemis.example.org"))

        XCTAssertEqual(openConversationId(navigation), 275)
    }

    func testPendingLinkIsDroppedWhenServerChangedBeforeReady() throws {
        let (handler, navigation) = makeHandler(isContentReady: false)

        handler.receive(url: try conversationLink("https://artemis.example.org"))
        server = URL(string: "https://another.example.org")
        handler.setContentReady(true)

        XCTAssertNil(navigation.selectedCourse, "A link of the previous server must not open on the new one")
        XCTAssertNil(navigation.otherServerLink)
    }

    func testDiscardedPendingLinkIsNotApplied() throws {
        let (handler, navigation) = makeHandler(isContentReady: false)

        handler.receive(url: try conversationLink("https://artemis.example.org"))
        handler.discardPendingLink()
        handler.setContentReady(true)

        XCTAssertNil(navigation.selectedCourse)
    }

    func testPendingLinkIsAppliedOnlyOnce() throws {
        let (handler, navigation) = makeHandler(isContentReady: false)

        handler.receive(url: try conversationLink("https://artemis.example.org"))
        handler.setContentReady(true)
        navigation.popToRoot()
        handler.setContentReady(false)
        handler.setContentReady(true)

        XCTAssertNil(navigation.selectedCourse, "The link must not open again when the content becomes ready again")
    }
}
