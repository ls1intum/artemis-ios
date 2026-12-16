import Common
import SharedModels
import XCTest
@testable import Messages

/// The search inside a conversation looks only at that conversation, waits until the search text has settled and shows
/// only the result of the latest text.
@MainActor
final class ConversationMessageSearchViewModelTests: XCTestCase {
    private actor SearchLog {
        private(set) var terms: [String] = []
        private(set) var channelIds: [[Int64]] = []

        func record(term: String) {
            terms.append(term)
        }

        func record(channelIds: [Int64]) {
            self.channelIds.append(channelIds)
        }
    }

    nonisolated private static func match(_ id: Int64) -> Message {
        var message = Message(id: id)
        message.content = "match \(id)"
        return message
    }

    /// The debounce time passes at once, unless the waiting task was cancelled by a newer search text.
    private func model(log: SearchLog = SearchLog(),
                       search: @escaping @Sendable (String) async -> DataState<[Message]>) -> ConversationMessageSearchViewModel {
        var service = DraftMessagesService(answer: { _ in .loading })
        service.search = { term in
            await log.record(term: term)
            return await search(term)
        }
        service.searchedChannelIds = { await log.record(channelIds: $0) }
        return ConversationMessageSearchViewModel(course: MessagesServiceStub.course,
                                                  conversation: MessagesServiceStub.conversation,
                                                  messagesService: service,
                                                  debounce: { try Task.checkCancellation() })
    }

    func testSearchesOnlyTheOpenConversation() async {
        let log = SearchLog()
        let model = model(log: log) { _ in .done(response: [Self.match(1)]) }

        model.searchText = "match"
        await model.searchTask?.value

        let channelIds = await log.channelIds
        XCTAssertEqual(channelIds, [[MessagesServiceStub.conversation.id]])
        XCTAssertEqual(model.state, .results([Self.match(1)]))
    }

    func testOnlyTheLatestSearchTextIsSearched() async {
        let log = SearchLog()
        let model = model(log: log) { _ in .done(response: [Self.match(1)]) }

        model.searchText = "a"
        model.searchText = "ab"
        await model.searchTask?.value

        let terms = await log.terms
        XCTAssertEqual(terms, ["ab"])
    }

    func testClearingTheSearchTextGoesBackToIdleWithoutSearching() async {
        let log = SearchLog()
        let model = model(log: log) { _ in .done(response: [Self.match(1)]) }
        model.searchText = "a"
        await model.searchTask?.value

        model.searchText = ""

        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.searchTask)
        let terms = await log.terms
        XCTAssertEqual(terms, ["a"])
    }

    func testTextOfOnlyWhitespaceIsNotSearched() async {
        let log = SearchLog()
        let model = model(log: log) { _ in .done(response: []) }

        model.searchText = "   "

        XCTAssertEqual(model.state, .idle)
        let terms = await log.terms
        XCTAssertEqual(terms, [])
    }

    func testSearchWithoutMatchesShowsEmptyResults() async {
        let model = model { _ in .done(response: []) }

        model.searchText = "nothing"
        await model.searchTask?.value

        XCTAssertEqual(model.state, .results([]))
    }

    func testFailedSearchCanBeRetried() async {
        let log = SearchLog()
        let model = model(log: log) { _ in
            let attempts = await log.terms.count
            return attempts == 1 ? .failure(error: UserFacingError(title: "Offline")) : .done(response: [Self.match(2)])
        }
        model.searchText = "match"
        await model.searchTask?.value
        XCTAssertEqual(model.state, .failed)

        model.retry()
        await model.searchTask?.value

        XCTAssertEqual(model.state, .results([Self.match(2)]))
    }
}
