import Common
import SharedModels
import SwiftUI
import XCTest
@testable import Messages

/// The member list of a channel is searched by name or login, because a channel can have hundreds of members spread over
/// pages of twenty. The answers of the server arrive in any order, and only the one for the current search is shown.
@MainActor
final class ChannelMemberSearchTests: XCTestCase {

    /// The conversation of the view model lives in the sheet's state; a test reads it on the main actor only.
    private final class ConversationBox: @unchecked Sendable {
        var conversation: Conversation

        init(_ conversation: Conversation) {
            self.conversation = conversation
        }
    }

    private func users(_ count: Int, startingAt first: Int64 = 1) -> [ConversationUser] {
        (first..<first + Int64(count)).map { id in
            var user = ConversationUser(id: id)
            user.login = "user\(id)"
            user.name = "User \(id)"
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

    private func loaded(_ model: ConversationInfoSheetViewModel) -> [Int64] {
        guard case .done(let members) = model.members else {
            return []
        }
        return members.map(\.id)
    }

    /// The gate is no observable state, so the test hands the main actor to the held request until it has arrived.
    private func waitUntilHolding(_ gate: NotificationMuteActionTests.Gate, _ description: String) async {
        for _ in 0..<1000 where !gate.isHolding {
            await Task.yield()
        }
        XCTAssertTrue(gate.isHolding, description)
    }

    // MARK: What is asked for

    func testWithoutSearchAllMembersAreLoadedFromTheFirstPage() async {
        let (model, calls) = makeModel(numberOfMembers: 3)
        calls.results[.init(searchText: "", page: 0)] = users(3)

        await model.loadMembers()

        XCTAssertEqual(calls.queries, [.init(searchText: "", page: 0)])
        XCTAssertEqual(loaded(model), [1, 2, 3])
    }

    func testSearchSendsTheTextWithoutSurroundingSpacesFromTheFirstPage() async {
        let (model, calls) = makeModel(numberOfMembers: 60)
        calls.results[.init(searchText: "", page: 1)] = users(20, startingAt: 21)
        calls.results[.init(searchText: "anna", page: 0)] = users(1, startingAt: 7)
        await model.loadNextMemberPage()

        model.searchText = "  anna "
        await model.searchMembers()

        XCTAssertEqual(calls.queries.last, .init(searchText: "anna", page: 0))
        XCTAssertEqual(model.page, 0)
        XCTAssertEqual(loaded(model), [7])
    }

    func testBlankSearchLoadsAllMembersAgain() async {
        let (model, calls) = makeModel(numberOfMembers: 3)
        calls.results[.init(searchText: "", page: 0)] = users(3)
        model.searchText = "   "

        await model.searchMembers()

        XCTAssertEqual(calls.queries, [.init(searchText: "", page: 0)])
        XCTAssertEqual(loaded(model), [1, 2, 3])
    }

    func testNextPageOfASearchKeepsTheText() async {
        let (model, calls) = makeModel(numberOfMembers: 100)
        calls.results[.init(searchText: "user", page: 0)] = users(20)
        calls.results[.init(searchText: "user", page: 1)] = users(5, startingAt: 21)
        model.searchText = "user"
        await model.searchMembers()

        await model.loadNextMemberPage()

        XCTAssertEqual(calls.queries.last, .init(searchText: "user", page: 1))
        XCTAssertEqual(loaded(model), [21, 22, 23, 24, 25])
    }

    // MARK: The page controls

    func testWithoutSearchTheNextPageFollowsTheNumberOfMembers() async {
        let (model, calls) = makeModel(numberOfMembers: 25)
        calls.results[.init(searchText: "", page: 0)] = users(20)
        calls.results[.init(searchText: "", page: 1)] = users(5, startingAt: 21)
        await model.loadMembers()
        XCTAssertTrue(model.hasNextMemberPage)

        await model.loadNextMemberPage()

        XCTAssertFalse(model.hasNextMemberPage)
    }

    func testSearchHasANextPageOnlyAfterAFullPage() async {
        let (model, calls) = makeModel(numberOfMembers: 100)
        calls.results[.init(searchText: "a", page: 0)] = users(20)
        calls.results[.init(searchText: "an", page: 0)] = users(3)

        model.searchText = "a"
        await model.searchMembers()
        XCTAssertTrue(model.hasNextMemberPage, "A full page may be followed by another, however many members the channel has.")

        model.searchText = "an"
        await model.searchMembers()
        XCTAssertFalse(model.hasNextMemberPage, "Three matches end the list, however many members the channel has.")
    }

    func testPageControlsAreShownForLargeChannelsAndOnLaterPages() async {
        let (small, smallCalls) = makeModel(numberOfMembers: 5)
        smallCalls.results[.init(searchText: "", page: 0)] = users(5)
        await small.loadMembers()
        XCTAssertFalse(small.showsMemberPageControls)

        let (large, largeCalls) = makeModel(numberOfMembers: 100)
        largeCalls.results[.init(searchText: "", page: 0)] = users(20)
        await large.loadMembers()
        XCTAssertTrue(large.showsMemberPageControls)

        let (searched, searchedCalls) = makeModel(numberOfMembers: 5)
        searchedCalls.results[.init(searchText: "user", page: 0)] = users(20)
        searchedCalls.results[.init(searchText: "user", page: 1)] = users(2, startingAt: 21)
        searched.searchText = "user"
        await searched.searchMembers()
        XCTAssertTrue(searched.showsMemberPageControls, "A full page of matches may continue, however few members the channel has.")
        await searched.loadNextMemberPage()
        XCTAssertTrue(searched.showsMemberPageControls, "The way back to the first page must stay.")
    }

    // MARK: Answers in the wrong order

    func testTheAnswerOfAnOutdatedSearchDoesNotReplaceTheCurrentOne() async {
        let (model, calls) = makeModel(numberOfMembers: 100)
        calls.results[.init(searchText: "an", page: 0)] = users(2, startingAt: 50)
        calls.results[.init(searchText: "anna", page: 0)] = users(1, startingAt: 7)
        let gate = NotificationMuteActionTests.Gate()
        calls.gates["an"] = gate
        model.searchText = "an"
        let outdated = Task { await model.searchMembers() }
        await waitUntilHolding(gate, "the first search waits for the server")

        model.searchText = "anna"
        await model.searchMembers()
        gate.open()
        await outdated.value

        XCTAssertEqual(loaded(model), [7], "The members of 'an' arrived after those of 'anna' and must not replace them.")
    }

    func testTheAnswerOfAnOutdatedPageDoesNotReplaceTheCurrentOne() async {
        let (model, calls) = makeModel(numberOfMembers: 100)
        calls.results[.init(searchText: "", page: 0)] = users(20)
        calls.results[.init(searchText: "", page: 1)] = users(20, startingAt: 21)
        calls.results[.init(searchText: "carla", page: 0)] = users(1, startingAt: 99)
        let gate = NotificationMuteActionTests.Gate()
        calls.gates[""] = gate
        let nextPage = Task { await model.loadNextMemberPage() }
        await waitUntilHolding(gate, "the next page waits for the server")

        model.searchText = "carla"
        await model.searchMembers()
        gate.open()
        await nextPage.value

        XCTAssertEqual(loaded(model), [99])
        XCTAssertEqual(model.page, 0)
    }
}
