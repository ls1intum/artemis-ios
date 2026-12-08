import Common
import Foundation
import Navigation
import XCTest
@testable import Iris

@MainActor
final class IrisSolutionOfferTests: XCTestCase {
    private let failure = UserFacingError(title: "Request failed")
    private let sessionId = 11

    // MARK: Decoding

    func testOfferDecodesWithItsChoicesBesideTheTextOfTheAnswer() throws {
        let message = try offerMessage(id: 3)

        let offer = try XCTUnwrap(message.solutionOffer)
        XCTAssertEqual(offer.knownChoices, [.tryMyself, .showSolution])
        XCTAssertNil(offer.response)
        XCTAssertEqual(message.content.compactMap(\.textContent), ["Here is why."])
    }

    func testUnknownChoiceOfANewerServerIsNotShown() throws {
        let message = try offerMessage(id: 3, choices: #"["TRY_MYSELF", "SOMETHING_NEW"]"#)

        XCTAssertEqual(try XCTUnwrap(message.solutionOffer).knownChoices, [.tryMyself])
    }

    func testMalformedOfferKeepsTheMessageReadable() throws {
        let message = try offerMessage(id: 3, choices: "42")

        XCTAssertNil(message.solutionOffer)
        XCTAssertEqual(message.content.compactMap(\.textContent), ["Here is why."])
    }

    func testChoiceRequestSendsOnlyTheChoice() throws {
        let request = IrisChatHttpServiceImpl.ChooseSolutionRequest(sessionId: 1, messageId: 2, choice: .showSolution)

        let body = try JSONDecoder().decode([String: String].self, from: JSONEncoder().encode(request))

        XCTAssertEqual(body, ["choice": "SHOW_SOLUTION"])
    }

    // MARK: Choosing

    func testChoosingSendsTheChoiceAndAwaitsTheAnswerOfIris() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(id: 3, response: clickResponse("SHOW_SOLUTION")))
        let viewModel = await loadedViewModel(service: service)
        XCTAssertTrue(viewModel.canChooseSolution(on: offer))

        await viewModel.chooseSolution(.showSolution, on: offer)

        XCTAssertEqual(service.choices, [Choice(sessionId: sessionId, messageId: 3, choice: .showSolution)])
        let answered = try XCTUnwrap(viewModel.messages.value?.last)
        XCTAssertEqual(answered.solutionOffer?.selectedChoice, .showSolution)
        XCTAssertFalse(viewModel.canChooseSolution(on: answered))
        XCTAssertTrue(viewModel.isAwaitingResponse)
    }

    func testDecliningTheSummaryAwaitsNoAnswer() async throws {
        let offer = try offerMessage(id: 3, choices: #"["SUMMARIZE", "SKIP_SUMMARY"]"#)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(
            id: 3, choices: #"["SUMMARIZE", "SKIP_SUMMARY"]"#, response: clickResponse("SKIP_SUMMARY")))
        let viewModel = await loadedViewModel(service: service)

        await viewModel.chooseSolution(.skipSummary, on: offer)

        XCTAssertEqual(viewModel.messages.value?.last?.solutionOffer?.selectedChoice, .skipSummary)
        XCTAssertFalse(viewModel.isAwaitingResponse)
    }

    func testOfferBeforeTheStudentsOwnMessageCanNoLongerBeChosen() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [offer, try userMessage(id: 4), try answerMessage(id: 5)])
        let viewModel = await loadedViewModel(service: service)

        await viewModel.chooseSolution(.tryMyself, on: offer)

        XCTAssertFalse(viewModel.canChooseSolution(on: offer))
        XCTAssertEqual(service.choices, [])
    }

    func testUnsentContextBlocksTheChoice() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        let viewModel = await loadedViewModel(service: service)

        viewModel.commitPendingSelection(SessionContext(mode: .lecture, entityId: 9))

        XCTAssertFalse(viewModel.canChooseSolution(on: offer))
    }

    func testRateLimitBlocksEveryChoiceButDecliningTheSummary() async throws {
        let offer = try offerMessage(id: 3, choices: #"["SUMMARIZE", "SKIP_SUMMARY"]"#)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        let viewModel = await loadedViewModel(service: service)

        viewModel.rateLimitInfo = IrisRateLimitInformation(currentMessageCount: 5, rateLimit: 5, rateLimitTimeframeHours: 24)
        await viewModel.chooseSolution(.summarize, on: offer)

        XCTAssertFalse(viewModel.canChooseSolution(.summarize, on: offer))
        XCTAssertTrue(viewModel.canChooseSolution(.skipSummary, on: offer))
        XCTAssertEqual(service.choices, [])
    }

    func testRateLimitFollowsTheRulesOfTheServer() {
        XCTAssertFalse(IrisRateLimitInformation(currentMessageCount: 99, rateLimit: -1, rateLimitTimeframeHours: -1).isExceeded)
        XCTAssertTrue(IrisRateLimitInformation(currentMessageCount: 0, rateLimit: 0, rateLimitTimeframeHours: 24).isExceeded)
        XCTAssertFalse(IrisRateLimitInformation(currentMessageCount: 4, rateLimit: 5, rateLimitTimeframeHours: 24).isExceeded)
        XCTAssertTrue(IrisRateLimitInformation(currentMessageCount: 6, rateLimit: 5, rateLimitTimeframeHours: 24).isExceeded)
    }

    func testFailedChoiceShowsTheErrorAndKeepsTheOfferOpen() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .failure(error: failure)
        let viewModel = await loadedViewModel(service: service)

        await viewModel.chooseSolution(.tryMyself, on: offer)

        XCTAssertEqual(viewModel.error?.localizedDescription, failure.localizedDescription)
        XCTAssertTrue(viewModel.canChooseSolution(on: offer))
    }

    func testLateResponseOfTheChoiceKeepsTheNewerStateOfTheOffer() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(id: 3, response: clickResponse("TRY_MYSELF")))
        let (reached, signalReached) = AsyncStream<Void>.makeStream()
        let (gate, openGate) = AsyncStream<Void>.makeStream()
        service.onChoose = {
            signalReached.yield()
            for await _ in gate { break }
        }
        let viewModel = await loadedViewModel(service: service)

        let choosing = Task { await viewModel.chooseSolution(.tryMyself, on: offer) }
        for await _ in reached { break }
        // The answer of Iris lands before the response of the click.
        let newer = [try userMessage(id: 2),
                     try offerMessage(id: 3, response: clickResponse("TRY_MYSELF", answerMessageId: 4)),
                     try answerMessage(id: 4)]
        service.messages = .done(response: newer)
        await viewModel.refreshMessages()
        openGate.yield()
        await choosing.value

        XCTAssertEqual(viewModel.messages.value, newer)
        XCTAssertFalse(viewModel.isAwaitingResponse)
    }

    // MARK: Helpers

    private func loadedViewModel(service: IrisChatHttpServiceStub) async -> IrisChatViewModel {
        let path = IrisSessionPath(sessionId: sessionId, coursePath: CoursePath(id: 1))
        let viewModel = IrisChatViewModel(sessionPath: path, session: nil, httpService: service)
        await viewModel.loadMessages()
        return viewModel
    }

    private func clickResponse(_ outcome: String, answerMessageId: Int? = nil) -> String {
        let answer = answerMessageId.map { #", "answerMessageId": \#($0)"# } ?? ""
        return #"{"via": "CLICK", "outcome": "\#(outcome)", "answeredAt": "2026-01-01T10:00:00Z"\#(answer)}"#
    }

    private func offerMessage(id: Int,
                              choices: String = #"["TRY_MYSELF", "SHOW_SOLUTION"]"#,
                              response: String? = nil) throws -> IrisMessageResponseDTO {
        let responseField = response.map { #", "response": \#($0)"# } ?? ""
        return try decode(#"""
        {"id": \#(id), "sender": "LLM", "content": [
            {"id": \#(id * 10), "type": "text", "textContent": "Here is why."},
            {"id": \#(id * 10 + 1), "type": "json", "attributes": {
                "type": "solution-offer", "chatMode": "PROGRAMMING_EXERCISE_CHAT", "entityId": 5,
                "choices": \#(choices)\#(responseField)}}
        ]}
        """#)
    }

    private func userMessage(id: Int) throws -> IrisMessageResponseDTO {
        try decode(#"{"id": \#(id), "sender": "USER", "content": [{"id": \#(id * 10), "type": "text", "textContent": "Question"}]}"#)
    }

    private func answerMessage(id: Int) throws -> IrisMessageResponseDTO {
        try decode(#"{"id": \#(id), "sender": "LLM", "content": [{"id": \#(id * 10), "type": "text", "textContent": "Answer"}]}"#)
    }

    private func decode(_ json: String) throws -> IrisMessageResponseDTO {
        try JSONDecoder().decode(IrisMessageResponseDTO.self, from: Data(json.utf8))
    }
}

private struct Choice: Equatable {
    let sessionId: Int
    let messageId: Int
    let choice: IrisSolutionChoice
}

private final class IrisChatHttpServiceStub: IrisChatHttpService {
    var messages: DataState<[IrisMessageResponseDTO]>
    var choiceResult: DataState<IrisMessageResponseDTO> = .loading
    var onChoose: (() async -> Void)?
    private(set) var choices: [Choice] = []

    private let unused = UserFacingError(title: "Not used by these tests")

    init(messages: [IrisMessageResponseDTO]) {
        self.messages = .done(response: messages)
    }

    func getMessages(sessionId: Int) async -> DataState<[IrisMessageResponseDTO]> {
        messages
    }

    func chooseSolution(sessionId: Int, messageId: Int, choice: IrisSolutionChoice) async -> DataState<IrisMessageResponseDTO> {
        choices.append(Choice(sessionId: sessionId, messageId: messageId, choice: choice))
        await onChoose?()
        return choiceResult
    }

    func getCurrentOrCreateSession(mode: IrisChatMode, entityId: Int) async -> DataState<IrisSession> {
        .failure(error: unused)
    }

    func createSession(courseId: Int) async -> DataState<IrisSession> {
        .failure(error: unused)
    }

    func getChatSessions(courseId: Int) async -> DataState<[IrisSessionDTO]> {
        .failure(error: unused)
    }

    func getChatSession(courseId: Int, sessionId: Int) async -> DataState<IrisSession> {
        .failure(error: unused)
    }

    func getSessionAndMessageCount() async -> DataState<IrisSessionCountDTO> {
        .failure(error: unused)
    }

    func deleteAllSessions() async -> NetworkResponse {
        .loading
    }

    func deleteSession(sessionId: Int) async -> NetworkResponse {
        .loading
    }

    func sendMessage(sessionId: Int, request: IrisMessageRequestDTO) async -> DataState<IrisMessageResponseDTO> {
        .failure(error: unused)
    }

    func resendMessage(sessionId: Int, messageId: Int) async -> DataState<IrisMessageResponseDTO> {
        .failure(error: unused)
    }

    func rateMessage(sessionId: Int, messageId: Int, helpful: Bool) async -> DataState<IrisMessageResponseDTO> {
        .failure(error: unused)
    }
}
