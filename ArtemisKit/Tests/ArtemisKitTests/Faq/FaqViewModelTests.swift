import APIClient
import Common
import SharedModels
import XCTest
@testable import Faq

@MainActor
final class FaqViewModelTests: XCTestCase {
    private let service = FaqStub()

    func testTutorsSeeProposedFaqs() async throws {
        service.managed = .done(response: [try faq(1, "ACCEPTED"), try faq(2, "PROPOSED"), try faq(3, "REJECTED")])
        let viewModel = try makeViewModel(isTutor: true)

        await viewModel.loadFaq()

        XCTAssertEqual(viewModel.faqs.value?.map(\.id), [1, 2])
    }

    func testStudentsOnlyAskForAcceptedFaqs() async throws {
        service.accepted = .done(response: [try faq(1, "ACCEPTED")])
        let viewModel = try makeViewModel(isTutor: false)

        await viewModel.loadFaq()

        XCTAssertEqual(viewModel.faqs.value?.map(\.id), [1])
    }

    func testOnlyAMissingEndpointLeadsToTheGeneralFaqs() {
        XCTAssertTrue(FaqServiceImpl.isEndpointMissing(.httpURLResponseError(statusCode: .badRequest, artemisError: nil)))
        XCTAssertTrue(FaqServiceImpl.isEndpointMissing(.httpURLResponseError(statusCode: .notFound, artemisError: nil)))
        XCTAssertFalse(FaqServiceImpl.isEndpointMissing(.httpURLResponseError(statusCode: .internalServerError, artemisError: nil)))
        XCTAssertFalse(FaqServiceImpl.isEndpointMissing(.networkError(error: URLError(.notConnectedToInternet))))
    }

    func testFailedRefreshKeepsTheFaqs() async throws {
        service.accepted = .done(response: [try faq(1, "ACCEPTED")])
        let viewModel = try makeViewModel(isTutor: false)
        await viewModel.loadFaq()
        service.accepted = .failure(error: UserFacingError(title: "offline"))

        await viewModel.loadFaq()

        XCTAssertEqual(viewModel.faqs.value?.map(\.id), [1])
        XCTAssertTrue(viewModel.showRefreshError)
    }

    func testAProposalNeedsAQuestionAndAnAnswer() async throws {
        let viewModel = try makeViewModel(isTutor: true)
        XCTAssertFalse(viewModel.hasProposalInput)
        for (question, answer) in [("", ""), ("Question", " \n"), (" ", "Answer")] {
            viewModel.proposedFaq.questionTitle = question
            viewModel.proposedFaq.questionAnswer = answer
            await viewModel.proposeFaq()
        }
        XCTAssertEqual(service.proposals, 0)
        XCTAssertTrue(viewModel.hasProposalInput)

        viewModel.proposedFaq.questionTitle = "Question"
        await viewModel.proposeFaq()

        XCTAssertEqual(service.proposals, 1)
    }
}

private extension FaqViewModelTests {
    func makeViewModel(isTutor: Bool) throws -> FaqViewModel {
        let course = try JSONDecoder().decode(CourseForOverviewDTO.self, from: Data(#"{"id": 1, "title": "Course"}"#.utf8))
        return FaqViewModel(course: course, faqService: service) { _ in isTutor }
    }

    func faq(_ id: Int, _ state: String) throws -> FaqDTO {
        let json = #"{"id": \#(id), "questionTitle": "Question", "questionAnswer": "Answer", "faqState": "\#(state)"}"#
        return try JSONDecoder().decode(FaqDTO.self, from: Data(json.utf8))
    }
}

@MainActor
private final class FaqStub: FaqService {
    var accepted: DataState<[FaqDTO]> = .loading
    var managed: DataState<[FaqDTO]> = .loading
    private(set) var proposals = 0

    // A main actor method has to say so to witness an async requirement, or it counts as nonisolated.
    @MainActor
    func getFaqs(for courseId: Int) async -> DataState<[FaqDTO]> { accepted }
    @MainActor
    func getFaqsForManagement(for courseId: Int) async -> DataState<[FaqDTO]> { managed }
    @MainActor
    func getFaq(with faqId: Int64, for courseId: Int) async -> DataState<FaqDTO> { .loading }
    @MainActor
    func proposeFaq(faq: FaqDTO, for courseId: Int) async -> DataState<FaqDTO> {
        proposals += 1
        return .done(response: faq)
    }
}
