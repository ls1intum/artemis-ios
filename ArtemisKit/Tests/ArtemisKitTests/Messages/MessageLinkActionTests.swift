import Common
import SharedModels
import SwiftUI
import UserStore
import XCTest
@testable import Messages
@testable import Navigation

/// Links in a message are routed into the app where they can be, and otherwise only web and e-mail links leave it.
@MainActor
final class MessageLinkActionTests: XCTestCase {
    private var reported: [URL] = []

    private func action(navigation: NavigationController = NavigationController()) throws -> MessageURLAction {
        let conversationViewModel = try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            skipLoadingData: true)
        let cellViewModel = MessageCellModel(course: MessagesServiceStub.course,
                                             conversationPath: nil,
                                             isHeaderVisible: false,
                                             roundBottomCorners: false,
                                             retryButtonAction: nil,
                                             messagesService: MessagesServiceStub())
        return MessageURLAction(conversationViewModel: conversationViewModel,
                                cellViewModel: cellViewModel,
                                navigationController: navigation,
                                tabs: CourseAvailableTabsDTO(),
                                externalLinkOpener: ExternalLinkOpener { [weak self] in self?.reported.append($0) })
    }

    func testLinkWithUnsupportedSchemeIsNotOpened() throws {
        let link = try XCTUnwrap(URL(string: "foo:bar"))

        XCTAssertEqual(OpenURLResultKind(try action().handle(url: link)), .discarded)
        XCTAssertEqual(reported, [link], "The presentation of the message says that the link cannot be opened")
    }

    func testLinkToAnotherAppIsNotOpened() throws {
        let link = try XCTUnwrap(URL(string: "tel:+49891234"))

        XCTAssertEqual(OpenURLResultKind(try action().handle(url: link)), .discarded)
        XCTAssertEqual(reported, [link])
    }

    func testWebAndMailLinksAreHandedToTheSystem() throws {
        let action = try action()

        for link in ["https://www.tum.de", "mailto:someone@example.org"] {
            XCTAssertEqual(OpenURLResultKind(action.handle(url: try XCTUnwrap(URL(string: link)))), .systemAction, link)
        }
        XCTAssertEqual(reported, [])
    }

    func testAttachmentOfTheServerStillOpensInTheApp() throws {
        let server = try XCTUnwrap(UserSessionFactory.shared.institution?.baseURL, "The test needs the server of the test host")
        let attachment = try XCTUnwrap(URL(string: "/api/core/files/attachments/1/original.pdf", relativeTo: server))

        XCTAssertEqual(OpenURLResultKind(try action().handle(url: attachment.absoluteURL)), .handled)
        XCTAssertEqual(reported, [])
    }

    func testMentionIsStillRoutedInsideTheApp() throws {
        let navigation = NavigationController()

        XCTAssertEqual(OpenURLResultKind(try action(navigation: navigation).handle(url: try XCTUnwrap(URL(string: "mention://channel/5")))), .handled)
        XCTAssertEqual(reported, [])
        XCTAssertFalse(navigation.tabPath.isEmpty, "The mentioned channel is pushed")
    }

    func testExerciseMentionOpensTheExerciseInTheOpenCourse() throws {
        let navigation = NavigationController()
        let courseId = MessagesServiceStub.course.id
        navigation.goToCourseConversation(courseId: courseId, conversationId: MessagesServiceStub.conversation.id)

        let mention = try XCTUnwrap(URL(string: "mention://exercise/9"))
        XCTAssertEqual(OpenURLResultKind(try action(navigation: navigation).handle(url: mention)), .handled)

        XCTAssertTrue(navigation.outerPath.isEmpty, "The stack below the open course is hidden, so the exercise must not go there")
        XCTAssertEqual(navigation.selectedCourse?.id, courseId)
        XCTAssertEqual(navigation.courseTab, .exercise)
        XCTAssertEqual((navigation.selectedPath as? ExercisePath)?.id, 9)
    }
}
