//
//  SearchTabViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 21.03.26.
//

import Common
import Extensions
import Foundation

@MainActor
@Observable
class SearchTabViewModel {
    let courseId: Int
    let irisEnabled: Bool
    let limitResults: Int?

    var searchTerm = ""
    var scope: SearchScope
    var selectedFilters = [SearchFilter]()

    var searchRequest: SearchRequest {
        .init(type: selectedFilters.first,
              courseId: scope == .course ? courseId : nil,
              searchTerm: searchTerm)
    }

    var searchResults: DataState<[SearchResultDTO]> = .loading
    var isLoading = false

    /// The server is asked for a term of this length or for suggestions without a term.
    private static let minimumTermLength = 3

    var isSearchTermTooShort: Bool {
        !searchTerm.isEmpty && searchTerm.count < Self.minimumTermLength
    }

    /// Tells the latest search from earlier ones, also from one with the same term.
    private var generation = 0
    private let service: SearchService
    private let debounce: Duration

    init(courseId: Int,
         irisEnabled: Bool,
         defaultScope: SearchScope = .course,
         limitResults: Int? = nil,
         service: SearchService = SearchServiceFactory.shared,
         debounce: Duration = .milliseconds(350)) {
        self.courseId = courseId
        self.irisEnabled = irisEnabled
        self.scope = defaultScope
        self.limitResults = limitResults
        self.service = service
        self.debounce = debounce
    }

    private var updateSearchTask: Task<(), Never>?
    /// Observes changes to search request related properties, sending a new request when values change
    private func observeChanges() {
        withObservationTracking {
            _ = searchRequest
        } onChange: { [weak self] in
            // The observation fires on whichever thread changed the value.
            Task { @MainActor [weak self] in
                guard let self else { return }
                let debounce = debounce
                updateSearchTask?.cancel()
                updateSearchTask = Task { [weak self] in
                    do {
                        try await Task.sleep(for: debounce)
                        await self?.performSearch()
                    } catch {
                        // task cancelled -> new change was triggered within the debounce time
                    }
                }
            }
        }
    }

    func performSearch() async {
        // Changes during the request have to start a new one.
        observeChanges()
        generation += 1
        let generation = generation

        guard !isSearchTermTooShort else {
            isLoading = false
            return
        }

        isLoading = true

        let request = searchRequest
        let results = await service.search(for: request.type?.apiFilterTypes,
                                           in: request.courseId,
                                           searchTerm: request.searchTerm)

        // A newer search replaces this one.
        guard !Task.isCancelled, generation == self.generation, request == searchRequest else { return }

        searchResults = results.map {
            let displayable = $0.filter(\.isDisplayable)
            if let limitResults {
                return Array(displayable.prefix(limitResults))
            }
            return displayable
        }
        isLoading = false
    }
}
