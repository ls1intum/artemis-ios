import Common
import SharedModels
import SwiftUI
import XCTest
@testable import Messages

/// Channel moderators make members moderators and take the role away again from the member list. The rules are those of
/// the web client: the creator of a channel keeps the role, and only those with moderation rights change it.
@MainActor
final class ChannelModeratorRoleTests: XCTestCase {

    /// The conversation of the view model lives in the sheet's state; a test reads and changes it on the main actor only.
    private final class ConversationBox: @unchecked Sendable {
        var conversation: Conversation

        init(_ conversation: Conversation) {
            self.conversation = conversation
        }
    }

    private let creator = ChannelModeratorRoleTests.member(id: 1, login: "anna", isModerator: true)
    private let moderator = ChannelModeratorRoleTests.member(id: 2, login: "ben", isModerator: true)
    private let student = ChannelModeratorRoleTests.member(id: 3, login: "carla", isModerator: false)

    private static func member(id: Int64, login: String?, isModerator: Bool) -> ConversationUser {
        var member = ConversationUser(id: id)
        member.login = login
        member.name = login?.capitalized
        member.isChannelModerator = isModerator
        return member
    }

    private func channel(hasModerationRights: Bool?) -> Conversation {
        var channel = Channel.mock
        channel.id = 10
        channel.creator = creator
        channel.hasChannelModerationRights = hasModerationRights
        return .channel(conversation: channel)
    }

    private func makeModel(conversation: Conversation? = nil,
                           isOffline: Bool = false,
                           afterwards: Conversation? = nil) -> (ConversationInfoSheetViewModel, ConversationBox, ModeratorRoleCalls) {
        let conversation = conversation ?? channel(hasModerationRights: true)
        let box = ConversationBox(conversation)
        let calls = ModeratorRoleCalls(members: [creator, moderator, student],
                                       conversations: [afterwards ?? conversation],
                                       isOffline: isOffline)
        let model = ConversationInfoSheetViewModel(
            course: MessagesServiceStub.course,
            conversation: Binding(get: { box.conversation }, set: { box.conversation = $0 }),
            messagesService: ModeratorRoleService(calls: calls))
        return (model, box, calls)
    }

    // MARK: Who may change which role

    func testAModeratorMayMakeAStudentAModerator() {
        let (model, _, _) = makeModel()

        XCTAssertTrue(model.canGrantModeratorRole(to: student))
        XCTAssertFalse(model.canRevokeModeratorRole(from: student))
    }

    func testAModeratorMayTakeTheRoleFromAnotherModerator() {
        let (model, _, _) = makeModel()

        XCTAssertTrue(model.canRevokeModeratorRole(from: moderator))
        XCTAssertFalse(model.canGrantModeratorRole(to: moderator))
    }

    func testTheCreatorKeepsTheRole() {
        let (model, _, _) = makeModel()

        XCTAssertFalse(model.canRevokeModeratorRole(from: creator))
        XCTAssertFalse(model.canGrantModeratorRole(to: creator))
    }

    func testWithoutModerationRightsNothingChanges() {
        for rights in [false, nil] as [Bool?] {
            let (model, _, _) = makeModel(conversation: channel(hasModerationRights: rights))

            XCTAssertFalse(model.canGrantModeratorRole(to: student), "rights: \(String(describing: rights))")
            XCTAssertFalse(model.canRevokeModeratorRole(from: moderator), "rights: \(String(describing: rights))")
        }
    }

    func testGroupChatsHaveNoModerators() {
        var groupChat = GroupChat(id: 5)
        groupChat.isMember = true
        let (model, _, _) = makeModel(conversation: .groupChat(conversation: groupChat))

        XCTAssertFalse(model.canGrantModeratorRole(to: student))
        XCTAssertFalse(model.canRevokeModeratorRole(from: moderator))
    }

    func testAMemberWithoutLoginCannotBeChanged() {
        let (model, _, _) = makeModel()
        let unknown = Self.member(id: 9, login: nil, isModerator: false)

        XCTAssertFalse(model.canGrantModeratorRole(to: unknown))
    }

    // MARK: Changing the role

    func testGrantingSendsTheLoginAndShowsTheNewModerator() async {
        let (model, _, calls) = makeModel()

        await model.setModeratorRole(true, for: student)

        XCTAssertEqual(calls.granted, [.init(courseId: MessagesServiceStub.course.id, channelId: 10, usernames: ["carla"])])
        XCTAssertEqual(calls.revoked, [])
        XCTAssertEqual(model.members.value?.first(where: { $0.id == student.id })?.isChannelModerator, true)
        XCTAssertFalse(model.showError)
    }

    func testRevokingSendsTheLoginAndShowsTheMemberWithoutTheRole() async {
        let (model, _, calls) = makeModel()

        await model.setModeratorRole(false, for: moderator)

        XCTAssertEqual(calls.revoked, [.init(courseId: MessagesServiceStub.course.id, channelId: 10, usernames: ["ben"])])
        XCTAssertEqual(calls.granted, [])
        XCTAssertEqual(model.members.value?.first(where: { $0.id == moderator.id })?.isChannelModerator, false)
    }

    func testTheConversationIsRefreshedBecauseTheRoleCanChangeTheOwnRights() async {
        let (model, box, _) = makeModel(afterwards: channel(hasModerationRights: false))

        await model.setModeratorRole(false, for: moderator)

        XCTAssertEqual((box.conversation.baseConversation as? Channel)?.hasChannelModerationRights, false)
    }

    func testAFailedChangeShowsTheErrorAndKeepsTheMembers() async {
        let (model, _, calls) = makeModel(isOffline: true)
        await model.loadMembers()

        await model.setModeratorRole(true, for: student)

        XCTAssertEqual(calls.granted.count, 1)
        XCTAssertEqual(model.error?.title, "Offline")
        XCTAssertEqual(model.members.value?.first(where: { $0.id == student.id })?.isChannelModerator, false)
    }

    func testAMemberWithoutLoginIsNotSent() async {
        let (model, _, calls) = makeModel()

        await model.setModeratorRole(true, for: Self.member(id: 9, login: nil, isModerator: false))

        XCTAssertEqual(calls.granted, [])
        XCTAssertTrue(model.showError)
    }
}
