import Common
import Foundation
import Navigation
import SharedModels
import XCTest
@testable import Iris

/// Loading the history runs concurrently with resumes and live replies, so each test controls the ordering explicitly.
@MainActor
final class IrisChatViewModelHistoryTests: XCTestCase {
    private func message(id: Int, helpful: Bool) throws -> IrisMessageResponseDTO {
        try JSONDecoder().decode(IrisMessageResponseDTO.self, from: Data(#"{"id":\#(id),"helpful":\#(helpful),"sender":"LLM","content":[]}"#.utf8))
    }

    private func session(_ messages: [IrisMessageResponseDTO]) -> IrisSession {
        IrisSession(id: 7, userId: 1, messages: messages, latestSuggestions: nil, title: nil,
                    creationDate: Date(timeIntervalSince1970: 0), mode: nil, entityId: 3, citationInfo: nil)
    }

    private func viewModel(_ service: HistoryService) -> IrisChatViewModel {
        IrisChatViewModel(sessionPath: IrisSessionPath(sessionId: 7, coursePath: CoursePath(id: 3)), session: nil, httpService: service)
    }

    func testFailedResumeDuringTheFirstLoadShowsTheFailure() async throws {
        let service = HistoryService()
        let model = viewModel(service)
        let first = Task { await model.loadMessages() }
        await service.waitForSuspendedRequest()

        await model.loadMessages()
        service.release(.failure(error: UserFacingError(title: "offline")))
        await first.value

        let showsFailure = if case .failure = model.messages { true } else { false }
        XCTAssertTrue(showsFailure, "\(model.messages)")
    }

    func testServerVersionReplacesAnOlderLocalCopyAndKeepsALiveReply() async throws {
        let service = HistoryService()
        let model = viewModel(service)
        model.messages = .done(response: [try message(id: 1, helpful: false)])
        let load = Task { await model.loadMessages() }
        await service.waitForSuspendedRequest()

        service.sendResponse = try message(id: 2, helpful: false)
        model.inputText = "Question"
        model.sendMessage()
        await waitUntil("live reply is shown") { model.messages.value?.contains { $0.id == 2 } == true }
        service.release(.done(response: session([try message(id: 1, helpful: true)])))
        await load.value

        XCTAssertEqual(model.messages.value?.map(\.id), [1, 2])
        XCTAssertEqual(model.messages.value?.first?.helpful, true)
    }

    func testRatingDuringALoadKeepsTheNewerLocalCopy() async throws {
        let service = HistoryService()
        let model = viewModel(service)
        model.messages = .done(response: [try message(id: 1, helpful: false), try message(id: 2, helpful: false)])
        let load = Task { await model.loadMessages() }
        await service.waitForSuspendedRequest()

        service.rateResponse = try message(id: 1, helpful: true)
        model.rateMessage(messageId: 1, helpful: true)
        await waitUntil("rating is shown") { model.messages.value?.first?.helpful == true }
        service.release(.done(response: session([try message(id: 1, helpful: false), try message(id: 2, helpful: true)])))
        await load.value

        XCTAssertEqual(model.messages.value?.map(\.id), [1, 2])
        XCTAssertEqual(model.messages.value?.map(\.helpful), [true, true])
    }
}

/// Suspends the first session request until the test releases it. Later requests fail at once.
@MainActor
private final class HistoryService: IrisChatHttpService {
    private var suspended: CheckedContinuation<DataState<IrisSession>, Never>?
    private var suspendedObserver: CheckedContinuation<Void, Never>?
    private var requests = 0
    var sendResponse: IrisMessageResponseDTO?
    var rateResponse: IrisMessageResponseDTO?

    func waitForSuspendedRequest() async {
        if suspended != nil { return }
        await withCheckedContinuation { suspendedObserver = $0 }
    }

    func release(_ result: DataState<IrisSession>) {
        suspended?.resume(returning: result)
        suspended = nil
    }

    @MainActor
    func getChatSession(courseId: Int, sessionId: Int) async -> DataState<IrisSession> {
        requests += 1
        guard requests == 1 else { return .failure(error: UserFacingError(title: "offline")) }
        return await withCheckedContinuation { continuation in
            suspended = continuation
            suspendedObserver?.resume()
            suspendedObserver = nil
        }
    }

    func getMessages(sessionId: Int) async -> DataState<[IrisMessageResponseDTO]> {
        .failure(error: UserFacingError(title: "offline"))
    }

    @MainActor
    func sendMessage(sessionId: Int, request: IrisMessageRequestDTO) async -> DataState<IrisMessageResponseDTO> {
        sendResponse.map { .done(response: $0) } ?? .loading
    }

    func getCurrentOrCreateSession(mode: IrisChatMode, entityId: Int) async -> DataState<IrisSession> { .loading }
    func createSession(courseId: Int) async -> DataState<IrisSession> { .loading }
    func getChatSessions(courseId: Int) async -> DataState<[IrisSessionDTO]> { .loading }
    func getSessionAndMessageCount() async -> DataState<IrisSessionCountDTO> { .loading }
    func deleteAllSessions() async -> NetworkResponse { .loading }
    func deleteSession(sessionId: Int) async -> NetworkResponse { .loading }
    func getMaterialVersion(unitId: Int) async -> DataState<DTO.LectureUnitMaterialVersions> { .loading }
    func resendMessage(sessionId: Int, messageId: Int) async -> DataState<IrisMessageResponseDTO> { .loading }

    @MainActor
    func rateMessage(sessionId: Int, messageId: Int, helpful: Bool) async -> DataState<IrisMessageResponseDTO> {
        rateResponse.map { .done(response: $0) } ?? .loading
    }
    func chooseSolution(sessionId: Int, messageId: Int, choice: IrisSolutionChoice) async -> DataState<IrisMessageResponseDTO> { .loading }
}
