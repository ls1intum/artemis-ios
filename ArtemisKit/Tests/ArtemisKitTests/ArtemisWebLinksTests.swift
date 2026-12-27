import SwiftUI
import XCTest
@testable import Navigation

/// The links that the app shares are the links of the web client, and the app opens them again.
@MainActor
final class ArtemisWebLinksTests: XCTestCase {
    private func links(_ server: String = "https://artemis.example.org") throws -> ArtemisWebLinks {
        ArtemisWebLinks(serverURL: try XCTUnwrap(URL(string: server)))
    }

    /// Opens `link` like a universal link while the user is signed in to `server`.
    private func open(_ link: URL, server: String = "https://artemis.example.org") -> NavigationController {
        let navigation = NavigationController()
        let handler = DeeplinkHandler(serverURL: { URL(string: server) })
        handler.setup(navigationController: navigation)
        handler.setContentReady(true)
        handler.receive(url: link)
        return navigation
    }

    // MARK: Form

    func testLinksHaveTheFormOfTheWebClient() throws {
        let links = try links()

        XCTAssertEqual(links.course(id: 3).absoluteString, "https://artemis.example.org/courses/3")
        XCTAssertEqual(links.exercise(id: 12, courseId: 3).absoluteString, "https://artemis.example.org/courses/3/exercises/12")
        XCTAssertEqual(links.lecture(id: 7, courseId: 3).absoluteString, "https://artemis.example.org/courses/3/lectures/7")
        XCTAssertEqual(links.conversation(id: 275, courseId: 3).absoluteString,
                       "https://artemis.example.org/courses/3/communication?conversationId=275")
    }

    func testMessageLinkIsTheLinkOfTheServerNotification() throws {
        XCTAssertEqual(try links().message(id: 51, conversationId: 275, courseId: 3).absoluteString,
                       "https://artemis.example.org/courses/3/communication?conversationId=275&focusPostId=51")
    }

    func testAnswerLinkIsTheLinkOfTheServerNotification() throws {
        XCTAssertEqual(try links().answer(id: 60, messageId: 51, conversationId: 275, courseId: 3).absoluteString,
                       "https://artemis.example.org/courses/3/communication?conversationId=275&focusPostId=51"
                           + "&openThreadOnFocus=1&messageId=51&focusReplyId=60")
    }

    func testLinksUseTheServerOfTheUser() throws {
        for server in ["https://other.example.org:8443/artemis", "https://other.example.org:8443/artemis/"] {
            XCTAssertEqual(try links(server).lecture(id: 7, courseId: 3).absoluteString,
                           "https://other.example.org:8443/artemis/courses/3/lectures/7")
        }
    }

    // MARK: Links in content

    func testRelativeLinkIsResolvedAgainstTheServer() throws {
        for server in ["https://example.org/artemis", "https://example.org/artemis/"] {
            let links = try links(server)
            XCTAssertEqual(links.resolve("/courses/3/faq?faqId=5")?.absoluteString, "https://example.org/artemis/courses/3/faq?faqId=5")
            XCTAssertEqual(links.resolve("courses/3")?.absoluteString, "https://example.org/artemis/courses/3")
        }
    }

    func testAbsoluteLinkIsNotChanged() throws {
        XCTAssertEqual(try links().resolve("https://example.com/a?b=1#c")?.absoluteString, "https://example.com/a?b=1#c")
        XCTAssertEqual(try links().resolve("//example.com/a")?.absoluteString, "https://example.com/a")
        XCTAssertEqual(try links().resolve("mailto:someone@example.com")?.absoluteString, "mailto:someone@example.com")
    }

    // MARK: Shared text

    func testFilesOfTheServerAreRecognised() throws {
        let links = ArtemisWebLinks(serverURL: try XCTUnwrap(URL(string: "https://artemis.example.org")))
        let files = ["https://artemis.example.org/api/core/files/a.pdf", "https://ARTEMIS.example.org:443/api/files/a.pdf"]
        let others = ["https://artemis.example.org/courses/3", "https://example.com/api/core/files/a.pdf"]

        XCTAssertTrue(try files.allSatisfy { links.isFile(try XCTUnwrap(URL(string: $0))) })
        XCTAssertFalse(try others.contains { links.isFile(try XCTUnwrap(URL(string: $0))) })
    }

    func testSharedTextIsTheTitleAndTheLink() throws {
        let url = try links().course(id: 3)

        XCTAssertEqual(SharedWebLink(title: "Algorithms", url: url).text, "Algorithms\n\nhttps://artemis.example.org/courses/3")
    }

    func testSharedTextWithoutATitleIsTheLink() throws {
        let url = try links().course(id: 3)

        XCTAssertEqual(SharedWebLink(title: nil, url: url).text, "https://artemis.example.org/courses/3")
        XCTAssertEqual(SharedWebLink(title: " ", url: url).text, "https://artemis.example.org/courses/3")
    }

    // MARK: Opening a shared link

    func testSharedCourseLinkOpensTheCourse() throws {
        let navigation = open(try links().course(id: 3))

        XCTAssertEqual(navigation.selectedCourse?.id, 3)
        XCTAssertNil(navigation.selectedPath)
    }

    func testSharedExerciseLinkOpensTheExercise() throws {
        let navigation = open(try links().exercise(id: 12, courseId: 3))

        XCTAssertEqual(navigation.selectedCourse?.id, 3)
        XCTAssertEqual((navigation.selectedPath as? ExercisePath)?.id, 12)
    }

    func testSharedLectureLinkOpensTheLecture() throws {
        let navigation = open(try links().lecture(id: 7, courseId: 3))

        XCTAssertEqual(navigation.selectedCourse?.id, 3)
        XCTAssertEqual((navigation.selectedPath as? LecturePath)?.id, 7)
    }

    func testSharedConversationLinkOpensTheConversation() throws {
        let navigation = open(try links().conversation(id: 275, courseId: 3))

        XCTAssertEqual(navigation.selectedCourse?.id, 3)
        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 275)
        XCTAssertNil(navigation.pendingThread)
    }

    func testSharedMessageAndAnswerLinksOpenTheThreadOfTheMessage() throws {
        let links = try links()

        for link in [
            links.message(id: 51, conversationId: 275, courseId: 3),
            links.answer(id: 60, messageId: 51, conversationId: 275, courseId: 3)
        ] {
            let navigation = open(link)

            XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 275)
            XCTAssertEqual(navigation.pendingThread?.postId, 51)
        }
    }
}
