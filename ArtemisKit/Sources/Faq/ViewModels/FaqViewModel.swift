//
//  FaqViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 24.10.24.
//

import Common
import Foundation
import SharedModels

@MainActor
@Observable
class FaqViewModel {
    let course: CourseForOverviewDTO

    private let faqService: FaqService
    private let isTutor: @MainActor (CourseForOverviewDTO) -> Bool
    var faqs: DataState<[FaqDTO]> = .loading

    var searchText = ""

    var proposedFaq = FaqDTO()
    var showProposalView = false
    var isLoading = false
    var error: UserFacingError?
    var canPropose: Bool {
        isTutor(course)
    }

    /// The error of a failed refresh, which keeps the FAQs that are already shown.
    var refreshError: UserFacingError?
    var showRefreshError = false

    /// The server refuses a FAQ without a question, and one without an answer helps nobody.
    var canSubmitProposal: Bool {
        !isLoading && !proposedFaq.questionTitle.isBlank && !proposedFaq.questionAnswer.isBlank
    }

    var hasProposalInput: Bool {
        !proposedFaq.questionTitle.isBlank || !proposedFaq.questionAnswer.isBlank
    }

    init(course: CourseForOverviewDTO,
         faqService: FaqService = FaqServiceFactory.shared,
         isTutor: @escaping @MainActor (CourseForOverviewDTO) -> Bool = { $0.isAtLeastTutorInCourse }) {
        self.course = course
        self.faqService = faqService
        self.isTutor = isTutor
    }

    func loadFaq() async {
        let allFaqs = canPropose
            ? await faqService.getFaqsForManagement(for: course.id)
            : await faqService.getFaqs(for: course.id)
        switch allFaqs {
        case .loading:
            faqs = .loading
        case .failure(let error):
            guard faqs.value != nil else {
                faqs = .failure(error: error)
                return
            }
            if !Task.isCancelled {
                refreshError = error
                showRefreshError = true
            }
        case .done(let response):
            if canPropose {
                faqs = .done(response: response.filter { $0.faqState != .rejected })
            } else {
                faqs = .done(response: response.filter { $0.faqState == .accepted })
            }
        }
    }

    func proposeFaq() async {
        guard canSubmitProposal else { return }
        isLoading = true
        defer {
            isLoading = false
        }

        let createdFaq = await faqService.proposeFaq(faq: proposedFaq, for: course.id)
        switch createdFaq {
        case .failure(let error):
            self.error = error
        case .done(let response):
            faqs.value?.append(response)
            showProposalView = false
        default:
            break
        }
    }
}

// MARK: FAQ+Search
extension FaqViewModel {
    var searchResults: [FaqDTO] {
        faqs.value?.filter {
            $0.questionTitle.localizedStandardContains(searchText) ||
            $0.questionAnswer.localizedStandardContains(searchText) ||
            $0.categories?.map(\.category).contains(where: { $0.localizedStandardContains(searchText) }) == true
        } ?? []
    }
}

private extension String {
    var isBlank: Bool {
        allSatisfy(\.isWhitespace)
    }
}
