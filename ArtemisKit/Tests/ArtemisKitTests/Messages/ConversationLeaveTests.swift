import Common
import Navigation
import SharedModels
import SwiftUI
import UserStore
import XCTest
@testable import Messages

/// Leaving a conversation closes it together with what was opened from it, but never a conversation that the user
/// opened while the request ran.
@MainActor
final class ConversationLeaveTests: XCTestCase {

    /// The conversation of the sheet lives in its view's state; a test reads and changes it on the main actor only.
    private final class ConversationBox: @unchecked Sendable {
        var conversation: Conversation

        init(_ conversation: Conversation) {
            self.conversation = conversation
        }
    }

    private let userSession = UserSessionFactory.shared
    private let courseId = MessagesServiceStub.course.id
    private var savedUser: Data?
    private var wasLoggedIn = false

    /// Leaving needs the login of the signed-in user. The session of the test host stays as it was.
    override func setUp() async throws {
        savedUser = UserDefaults.standard.data(forKey: "User")
        wasLoggedIn = userSession.isLoggedIn
        if !wasLoggedIn {
            userSession.setUserLoggedIn(isLoggedIn: true)
        }
        let json = #"{"id":1,"login":"user1","name":"U","firstName":"U","email":"u@example.com","langKey":"en"}"#
        userSession.user = try JSONDecoder().decode(Account.self, from: Data(json.utf8))
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedUser, forKey: "User")
        if !wasLoggedIn {
            // Ending a session clears the cookies and the URL cache, which the UI thread must not wait for.
            let session = userSession
            await Task.detached(priority: .utility) {
                session.setUserLoggedIn(isLoggedIn: false)
            }.value
        }
    }

    private func makeSheet(calls: MemberSearchCalls) -> ConversationInfoSheetViewModel {
        var chat = GroupChat(id: 449)
        chat.isMember = true
        let box = ConversationBox(.groupChat(conversation: chat))
        return ConversationInfoSheetViewModel(course: MessagesServiceStub.course,
                                              conversation: Binding(get: { box.conversation }, set: { box.conversation = $0 }),
                                              messagesService: MemberSearchService(calls: calls))
    }

    private func openChatWithThread() -> NavigationController {
        let navigation = NavigationController()
        navigation.goToCourseConversation(courseId: courseId, conversationId: 449)
        navigation.goToThread(for: 21, in: .groupChat(conversation: GroupChat(id: 449)), courseId: courseId)
        return navigation
    }

    func testLeavingClosesTheConversationAndItsThread() async {
        let calls = MemberSearchCalls()
        let navigation = openChatWithThread()

        await makeSheet(calls: calls).leave(closing: navigation)

        XCTAssertEqual(calls.removals, [449])
        XCTAssertNil(navigation.selectedPath, "The left conversation must not stay open")
        XCTAssertTrue(navigation.tabPath.isEmpty, "Its thread must not stay open")
    }

    func testAFailedLeaveKeepsTheConversationOpen() async {
        let calls = MemberSearchCalls()
        calls.removalResult = .failure(error: UserFacingError(title: "Offline"))
        let navigation = openChatWithThread()
        let sheet = makeSheet(calls: calls)

        await sheet.leave(closing: navigation)

        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 449)
        XCTAssertFalse(navigation.tabPath.isEmpty)
        XCTAssertFalse(sheet.isLoading, "The sheet must be usable again after the failure")
    }

    func testAConversationOpenedWhileLeavingStaysOpen() async {
        let calls = MemberSearchCalls()
        let navigation = openChatWithThread()
        calls.onRemoval = {
            // The removal event closed the conversation, and the user opened another one before the answer arrived.
            navigation.closeConversation()
            navigation.goToCourseConversation(courseId: self.courseId, conversationId: 500)
        }

        await makeSheet(calls: calls).leave(closing: navigation)

        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 500)
    }

    func testAConversationPushedWhileLeavingStaysOpen() async {
        let calls = MemberSearchCalls()
        let navigation = NavigationController()
        // The left chat was opened from a mention in another conversation, which stays selected below it.
        navigation.goToCourseConversation(courseId: courseId, conversationId: 300)
        navigation.tabPath.append(ConversationPath(id: 449, coursePath: CoursePath(id: courseId)))
        calls.onRemoval = {
            // The user dismissed the sheet, went back and opened another conversation from a mention.
            navigation.tabPath = NavigationPath()
            navigation.tabPath.append(ConversationPath(id: 500, coursePath: CoursePath(id: self.courseId)))
        }

        await makeSheet(calls: calls).leave(closing: navigation)

        XCTAssertEqual((navigation.selectedPath as? ConversationPath)?.id, 300)
        XCTAssertEqual(navigation.tabPath.count, 1, "The conversation opened meanwhile must stay open")
    }
}
