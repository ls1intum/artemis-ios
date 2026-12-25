import Common
import Navigation
import Observation
import SwiftUI
import XCTest
@testable import CourseView
@testable import Search

@MainActor
final class SearchTabViewModelTests: XCTestCase {
    private let service = SearchStub()

    func testAChangeDuringARequestStartsANewSearch() async throws {
        let viewModel = makeViewModel()
        viewModel.searchTerm = "first"
        let firstSearch = Task { await viewModel.performSearch() }
        await waitUntil("The first request runs") { self.service.terms == ["first"] }

        viewModel.searchTerm = "second"
        await waitUntil("The second request runs") { self.service.terms == ["first", "second"] }
        service.answer("second", with: [try result("exercise", id: 2)])
        await waitUntil("The second answer is shown") { viewModel.searchResults.value?.first?.id == "2" }
        service.answer("first", with: [try result("exercise", id: 1)])
        await firstSearch.value

        XCTAssertEqual(viewModel.searchResults.value?.map(\.id), ["2"], "A late answer must not replace a newer one")
        XCTAssertFalse(viewModel.isLoading)
    }

    func testAReturnToTheFormerTermIgnoresTheFormerAnswer() async throws {
        let viewModel = makeViewModel()
        viewModel.searchTerm = "first"
        let firstSearch = Task { await viewModel.performSearch() }
        await waitUntil("The first request runs") { self.service.terms == ["first"] }
        viewModel.searchTerm = "second"
        await waitUntil("The second request runs") { self.service.terms == ["first", "second"] }

        viewModel.searchTerm = "first"
        await waitUntil("The third request runs") { self.service.terms == ["first", "second", "first"] }
        service.answer("first", with: [try result("exercise", id: 1)])
        await firstSearch.value
        XCTAssertNil(viewModel.searchResults.value, "This answer belongs to the first search")
        service.answer("first", with: [try result("exercise", id: 3)])
        await waitUntil("The third answer is shown") { viewModel.searchResults.value != nil }

        XCTAssertEqual(viewModel.searchResults.value?.map(\.id), ["3"])
        service.answer("second", with: [])
    }

    func testATermThatIsTooShortEndsTheLoadingState() async {
        let viewModel = makeViewModel()
        viewModel.searchTerm = "first"
        let search = Task { await viewModel.performSearch() }
        await waitUntil("The request runs") { self.service.terms == ["first"] }

        viewModel.searchTerm = "fi"
        await waitUntil("Nothing is loading") { !viewModel.isLoading }
        service.answer("first", with: [])
        await search.value

        XCTAssertTrue(viewModel.isSearchTermTooShort)
        XCTAssertEqual(service.terms, ["first"])
        XCTAssertNil(viewModel.searchResults.value)
    }

    func testOnlyResultsThatCanBeShownCount() async throws {
        let viewModel = makeViewModel(limitResults: 1)
        let search = Task { await viewModel.performSearch() }
        await waitUntil("The request runs") { self.service.terms == [""] }
        service.answer("", with: [try result("course", id: 1), try result("exam", id: 2), try result("exercise", id: 3)])
        await search.value

        XCTAssertEqual(viewModel.searchResults.value?.map(\.id), ["3"])
    }

    func testFaqsWithoutATabKeepThePreviousTab() {
        XCTAssertEqual(CourseView.tab(behindFaq: .search, visibleTabs: [.iris, .search, .exercise]), .search)
        XCTAssertEqual(CourseView.tab(behindFaq: .faq, visibleTabs: [.iris, .search, .exercise]), .iris)
    }
}

private extension SearchTabViewModelTests {
    func makeViewModel(limitResults: Int? = nil) -> SearchTabViewModel {
        SearchTabViewModel(courseId: 1, irisEnabled: false, limitResults: limitResults, service: service, debounce: .zero)
    }

    func result(_ type: String, id: Int) throws -> SearchResultDTO {
        try JSONDecoder().decode(SearchResultDTO.self, from: Data(#"{"type": "\#(type)", "id": "\#(id)"}"#.utf8))
    }
}

/// Answers each search only when the test says so, the oldest one first.
@MainActor
@Observable
private final class SearchStub: SearchService {
    private(set) var terms: [String] = []
    private var pending: [(term: String, continuation: CheckedContinuation<[SearchResultDTO], Never>)] = []

    func answer(_ term: String, with results: [SearchResultDTO]) {
        guard let index = pending.firstIndex(where: { $0.term == term }) else { return }
        pending.remove(at: index).continuation.resume(returning: results)
    }

    // A main actor method has to say so to witness an async requirement, or it counts as nonisolated.
    @MainActor
    func search(for types: [SearchFilterType]?, in courseId: Int?, searchTerm: String) async -> DataState<[SearchResultDTO]> {
        .done(response: await withCheckedContinuation {
            pending.append((searchTerm, $0))
            terms.append(searchTerm)
        })
    }
}
