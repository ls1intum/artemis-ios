import SwiftUI
import XCTest
@testable import ArtemisKit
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

    func testExerciseLinksOfTheWebClientOpenTheExercise() throws {
        for path in ["5", "text-exercises/5", "quiz-exercises/5/live", "modeling-exercises/5/participate/9"] {
            let (handler, navigation) = makeHandler()

            handler.handle(url: try XCTUnwrap(URL(string: "https://artemis.example.org/courses/3/exercises/\(path)")))

            XCTAssertEqual((navigation.selectedPath as? ExercisePath)?.id, 5, path)
            XCTAssertFalse(navigation.showDeeplinkNotSupported, path)
        }
    }

    func testCourseTabLinksOpenTheTab() throws {
        let tabs: [(String, TabIdentifier)] = [("exercises", .exercise), ("lectures", .lecture), ("messages", .communication),
                                               ("communication", .communication), ("faq", .faq), ("iris", .iris)]
        for (path, tab) in tabs {
            let (handler, navigation) = makeHandler()

            handler.handle(url: try XCTUnwrap(URL(string: "https://artemis.example.org/courses/3/\(path)")))

            XCTAssertEqual(navigation.courseTab, tab, path)
            XCTAssertEqual(navigation.selectedCourse?.id, 3, path)
        }
    }

    func testUnknownCoursePageIsStillReported() throws {
        let (handler, navigation) = makeHandler()

        handler.handle(url: try XCTUnwrap(URL(string: "https://artemis.example.org/courses/3/statistics")))

        XCTAssertTrue(navigation.showDeeplinkNotSupported)
    }

    func testLectureUnitLinkOfTheWebClientOpensTheUnit() throws {
        let (handler, navigation) = makeHandler()

        handler.handle(url: try XCTUnwrap(URL(string: "https://artemis.example.org/courses/3/lectures/4?unit=7&page=2")))

        let target = try XCTUnwrap(navigation.lectureMediaPath.first?.target)
        XCTAssertEqual(target.unitId, 7)
        XCTAssertEqual(target.page, 2)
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

    func testNotificationTapFromOutsideTheMainActorAppliesLinkBeforeCompleting() async {
        let (handler, navigation) = makeHandler()

        // UserNotifications may call its delegate outside the main actor, which a detached task reproduces.
        let completedOnMainThread = await withCheckedContinuation { continuation in
            Task.detached {
                AppDelegate.handOff(action: nil,
                                    targetURL: "courses/3/communication?conversationId=275",
                                    deeplinkHandler: handler) {
                    continuation.resume(returning: Thread.isMainThread)
                }
            }
        }

        XCTAssertTrue(completedOnMainThread, "iOS must be told that the tap was handled only after the hand-off")
        XCTAssertEqual(openConversationId(navigation), 275)
    }

    func testNewerConversationLinkReplacesThreadOfOlderLink() async throws {
        let (handler, navigation) = makeHandler()
        let threadLink = try XCTUnwrap(URL(string: "https://artemis.example.org/courses/3/communication?conversationId=462&focusPostId=10"))

        handler.receive(url: threadLink)
        handler.receive(url: try conversationLink("https://artemis.example.org"))
        // Lets any navigation that a handler left for later finish, so that the final stack is asserted.
        for _ in 0..<50 {
            await Task.yield()
        }

        XCTAssertEqual(openConversationId(navigation), 275)
        XCTAssertTrue(navigation.tabPath.isEmpty, "The thread of the older link must not stay above the newer conversation")
    }
}
