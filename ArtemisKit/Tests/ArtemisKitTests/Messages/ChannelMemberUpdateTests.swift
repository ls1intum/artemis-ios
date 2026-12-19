import Common
import SharedModels
import SwiftUI
import XCTest
@testable import Messages

/// The member list of the info sheet follows the changes the server announces while the sheet is open: roles, members
/// that join and members that leave. The list is loaded again, and only the newest answer is shown.
@MainActor
final class ChannelMemberUpdateTests: XCTestCase {

    /// The conversation of the view model lives in the sheet's state; a test reads it on the main actor only.
    private final class ConversationBox: @unchecked Sendable {
        var conversation: Conversation

        init(_ conversation: Conversation) {
            self.conversation = conversation
        }
    }

    private func users(_ count: Int, startingAt first: Int64 = 1, moderators: Set<Int64> = []) -> [ConversationUser] {
        (first..<first + Int64(count)).map { id in
            var user = ConversationUser(id: id)
            user.login = "user\(id)"
            user.isChannelModerator = moderators.contains(id)
            return user
        }
    }

    private func makeModel(numberOfMembers: Int) -> (ConversationInfoSheetViewModel, MemberSearchCalls) {
        var channel = Channel.mock
        channel.id = 10
        channel.numberOfMembers = numberOfMembers
        let box = ConversationBox(.channel(conversation: channel))
        let calls = MemberSearchCalls()
        let model = ConversationInfoSheetViewModel(
            course: MessagesServiceStub.course,
            conversation: Binding(get: { box.conversation }, set: { box.conversation = $0 }),
            messagesService: MemberSearchService(calls: calls))
        return (model, calls)
    }

    private func loaded(_ model: ConversationInfoSheetViewModel) -> [ConversationUser] {
        guard case .done(let members) = model.members else {
            return []
        }
        return members
    }

    /// The gate is no observable state, so the test hands the main actor to the held request until it has arrived.
    private func waitUntilHolding(_ gate: NotificationMuteActionTests.Gate, _ description: String) async {
        for _ in 0..<1000 where !gate.isHolding {
            await Task.yield()
        }
        XCTAssertTrue(gate.isHolding, description)
    }

    func testAnAnnouncedChangeShowsTheNewRoleOfAMember() async {
        let (model, calls) = makeModel(numberOfMembers: 3)
        calls.results[.init(searchText: "", page: 0)] = users(3)
        await model.loadMembers()
        calls.results[.init(searchText: "", page: 0)] = users(3, moderators: [2])

        await model.reloadMembers()

        XCTAssertEqual(loaded(model).filter { $0.isChannelModerator == true }.map(\.id), [2])
    }

    func testAnOlderAnswerDoesNotReplaceTheAnswerOfALaterChange() async {
        let (model, calls) = makeModel(numberOfMembers: 3)
        calls.results[.init(searchText: "", page: 0)] = users(3)
        let gate = NotificationMuteActionTests.Gate()
        calls.gates[""] = gate
        let older = Task { await model.reloadMembers() }
        await waitUntilHolding(gate, "the first reload waits for the server")

        // A second change arrives while the server still answers the first one, and its answer comes first.
        calls.gates[""] = nil
        calls.results[.init(searchText: "", page: 0)] = users(3, moderators: [3])
        await model.reloadMembers()
        gate.open()
        await older.value

        XCTAssertEqual(loaded(model).filter { $0.isChannelModerator == true }.map(\.id), [3],
                       "The members from before the second change arrived last and must not replace the newer ones.")
    }

    func testARemovalThatEmptiesTheLastPageShowsThePageBefore() async {
        let (model, calls) = makeModel(numberOfMembers: 21)
        calls.results[.init(searchText: "", page: 0)] = users(20)
        calls.results[.init(searchText: "", page: 1)] = users(1, startingAt: 21)
        await model.loadNextMemberPage()
        XCTAssertEqual(loaded(model).map(\.id), [21])

        // The only member of the last page left the channel.
        calls.results[.init(searchText: "", page: 1)] = []
        await model.reloadMembers()

        XCTAssertEqual(model.page, 0)
        XCTAssertEqual(loaded(model).map(\.id), Array(1...20))
    }

    func testARemovalThatEmptiesSeveralPagesShowsTheLastPageWithMembers() async {
        let (model, calls) = makeModel(numberOfMembers: 41)
        calls.results[.init(searchText: "", page: 0)] = users(20)
        calls.results[.init(searchText: "", page: 1)] = users(20, startingAt: 21)
        calls.results[.init(searchText: "", page: 2)] = users(1, startingAt: 41)
        await model.loadNextMemberPage()
        await model.loadNextMemberPage()
        XCTAssertEqual(model.page, 2)

        // Twenty-two members left the channel at once.
        calls.results[.init(searchText: "", page: 1)] = []
        calls.results[.init(searchText: "", page: 2)] = []
        await model.reloadMembers()

        XCTAssertEqual(model.page, 0)
        XCTAssertEqual(loaded(model).map(\.id), Array(1...20))
    }

    func testAnOlderReloadThatIsAnsweredLateDoesNotTurnThePage() async {
        let (model, calls) = makeModel(numberOfMembers: 41)
        calls.results[.init(searchText: "", page: 0)] = users(20)
        calls.results[.init(searchText: "", page: 1)] = users(20, startingAt: 21)
        calls.results[.init(searchText: "", page: 2)] = users(1, startingAt: 41)
        await model.loadNextMemberPage()
        await model.loadNextMemberPage()

        // The only member of the last page left, and the server announced two changes.
        calls.results[.init(searchText: "", page: 2)] = []
        let olderGate = NotificationMuteActionTests.Gate()
        calls.pageGates[.init(searchText: "", page: 2)] = olderGate
        let older = Task { await model.reloadMembers() }
        await waitUntilHolding(olderGate, "the first reload waits for the server")
        calls.pageGates[.init(searchText: "", page: 2)] = nil
        let newerGate = NotificationMuteActionTests.Gate()
        calls.pageGates[.init(searchText: "", page: 1)] = newerGate
        let newer = Task { await model.reloadMembers() }
        await waitUntilHolding(newerGate, "the second reload has stepped back to the page before")

        olderGate.open()
        await older.value
        newerGate.open()
        await newer.value

        XCTAssertEqual(model.page, 1)
        XCTAssertEqual(loaded(model).map(\.id), Array(21...40))
    }
}
