import Common
import SharedModels
import XCTest
@testable import Messages

/// The message search waits until the search text has settled and shows only the result of the latest text.
@MainActor
final class ConversationSearchViewModelTests: XCTestCase {
    private actor SearchLog {
        private(set) var terms: [String] = []

        func record(_ term: String) {
            terms.append(term)
        }
    }

    /// Holds a search until it is opened. Cancelling the waiting task does not end the wait.
    private actor Gate {
        private var isOpen = false
        private var waiting: CheckedContinuation<Void, Never>?

        func wait() async {
            guard !isOpen else {
                return
            }
            await withCheckedContinuation { waiting = $0 }
        }

        func open() {
            isOpen = true
            waiting?.resume()
            waiting = nil
        }
    }

    nonisolated private static func match(_ id: Int64) -> Message {
        var message = Message(id: id)
        message.content = "match \(id)"
        return message
    }

    /// The debounce time passes at once, unless the waiting task was cancelled by a newer search text.
    private func model(search: @escaping @Sendable (String) async -> DataState<[Message]>) -> ConversationSearchViewModel {
        var service = DraftMessagesService(answer: { _ in .loading })
        service.search = search
        let parent = MessagesAvailableViewModel(course: MessagesServiceStub.course, messagesService: service)
        let list = ConversationListViewModel(parentViewModel: parent, conversations: [])
        return ConversationSearchViewModel(conversationListViewModel: list, messagesService: service,
                                           debounce: { try Task.checkCancellation() })
    }

    func testOnlyTheLatestSearchTextIsSearched() async {
        let log = SearchLog()
        let model = model { term in
            await log.record(term)
            return .done(response: [Self.match(1)])
        }

        model.searchText = "a"
        model.searchText = "ab"
        await model.searchTask?.value

        let terms = await log.terms
        XCTAssertEqual(terms, ["ab"])
        XCTAssertEqual(model.messages.map(\.id), [1])
        XCTAssertFalse(model.isLoading)
    }

    func testClearingTheSearchTextRemovesTheMessagesWithoutSearching() async {
        let log = SearchLog()
        let model = model { term in
            await log.record(term)
            return .done(response: [Self.match(1)])
        }
        model.searchText = "a"
        await model.searchTask?.value

        model.searchText = ""

        let terms = await log.terms
        XCTAssertEqual(terms, ["a"])
        XCTAssertTrue(model.messages.isEmpty)
        XCTAssertNil(model.searchTask)
    }

    func testResultOfAnOutdatedSearchTextIsDropped() async {
        let (started, startedContinuation) = AsyncStream.makeStream(of: String.self)
        let gate = Gate()
        let model = model { term in
            startedContinuation.yield(term)
            if term == "a" {
                await gate.wait()
            }
            return .done(response: [Self.match(term == "a" ? 1 : 2)])
        }
        var startedTerms = started.makeAsyncIterator()

        model.searchText = "a"
        let outdated = model.searchTask
        _ = await startedTerms.next()
        model.searchText = "ab"
        await model.searchTask?.value
        await gate.open()
        await outdated?.value

        XCTAssertEqual(model.messages.map(\.id), [2])
        XCTAssertFalse(model.isLoading)
    }

    func testFailedSearchShowsNoMessages() async {
        let model = model { _ in .failure(error: UserFacingError(title: "failed")) }
        model.messages = [Self.match(1)]

        model.searchText = "a"
        await model.searchTask?.value

        XCTAssertTrue(model.messages.isEmpty)
        XCTAssertFalse(model.isLoading)
    }
}
