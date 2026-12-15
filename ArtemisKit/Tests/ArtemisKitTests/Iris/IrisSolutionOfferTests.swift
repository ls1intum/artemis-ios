import APIClient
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
        XCTAssertEqual(offer.chatMode, .programmingExercise)
        XCTAssertEqual(offer.entityId, 5)
        XCTAssertNil(offer.response)
        XCTAssertEqual(message.content.compactMap(\.textContent), ["Here is why."])
    }

    func testUnknownAndRepeatedChoicesAreNotShown() throws {
        let message = try offerMessage(id: 3, choices: #"["TRY_MYSELF", "SOMETHING_NEW", "TRY_MYSELF"]"#)

        XCTAssertEqual(try XCTUnwrap(message.solutionOffer).knownChoices, [.tryMyself])
    }

    func testOfferWithoutChoicesIsStillAnOffer() throws {
        let message = try offerMessage(id: 3, choices: nil)

        XCTAssertEqual(try XCTUnwrap(message.solutionOffer).knownChoices, [])
    }

    func testMalformedOfferKeepsTheMessageReadable() throws {
        let message = try offerMessage(id: 3, choices: "42")

        XCTAssertNil(message.solutionOffer)
        XCTAssertEqual(message.content.compactMap(\.textContent), ["Here is why."])
    }

    func testChoiceRequestPostsOnlyTheChoiceToTheOffer() throws {
        let request = IrisChatHttpServiceImpl.ChooseSolutionRequest(sessionId: 1, messageId: 2, choice: .showSolution)

        let body = try JSONDecoder().decode([String: String].self, from: JSONEncoder().encode(request))

        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.resourceName, "api/iris/sessions/1/messages/2/solution-choice")
        XCTAssertEqual(body, ["choice": "SHOW_SOLUTION"])
    }

    // MARK: Choosing

    func testChoosingSendsTheChoiceAndShowsItAsChosen() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(id: 3, response: clickResponse("SHOW_SOLUTION")))
        let viewModel = await loadedViewModel(service: service)
        XCTAssertTrue(viewModel.canChooseSolution(.showSolution, on: offer))

        await viewModel.chooseSolution(.showSolution, on: offer)

        XCTAssertEqual(service.choices, [SolutionChoiceRequest(sessionId: sessionId, messageId: 3, choice: .showSolution)])
        let answered = try XCTUnwrap(viewModel.messages.value?.last)
        XCTAssertEqual(answered.solutionOffer?.selectedChoice, .showSolution)
        XCTAssertFalse(viewModel.canChooseSolution(.tryMyself, on: answered))
    }

    func testChoiceWaitsForTheAnswerOfIrisUntilItArrives() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(id: 3, response: clickResponse("TRY_MYSELF")))
        let viewModel = await loadedViewModel(service: service)

        await viewModel.chooseSolution(.tryMyself, on: offer)
        XCTAssertTrue(viewModel.isAwaitingResponse)

        service.messages = .done(response: [try userMessage(id: 2),
                                            try offerMessage(id: 3, response: clickResponse("TRY_MYSELF", answerMessageId: 4)),
                                            try answerMessage(id: 4)])
        await viewModel.refreshMessages()

        XCTAssertFalse(viewModel.isAwaitingResponse)
    }

    func testOfferReopenedAfterAFailedRunEndsTheWaitAndCanBeChosenAgain() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(id: 3, response: clickResponse("TRY_MYSELF")))
        let viewModel = await loadedViewModel(service: service)
        await viewModel.chooseSolution(.tryMyself, on: offer)

        service.messages = .done(response: [try userMessage(id: 2), offer])
        await viewModel.refreshMessages()

        XCTAssertFalse(viewModel.isAwaitingResponse)
        XCTAssertTrue(viewModel.canChooseSolution(.tryMyself, on: offer))
    }

    func testUnansweredClickFromAnEarlierVisitShowsNoLoadingIndicator() async throws {
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2),
                                                         try offerMessage(id: 3, response: clickResponse("SHOW_SOLUTION"))])

        let viewModel = await loadedViewModel(service: service)

        XCTAssertFalse(viewModel.isAwaitingResponse)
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

    func testChoiceTheOfferDoesNotMakeIsNotSent() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        let viewModel = await loadedViewModel(service: service)

        await viewModel.chooseSolution(.skipSummary, on: offer)

        XCTAssertFalse(viewModel.canChooseSolution(.skipSummary, on: offer))
        XCTAssertEqual(service.choices, [])
    }

    func testOfferBeforeTheStudentsOwnMessageCanNoLongerBeChosen() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [offer, try userMessage(id: 4), try answerMessage(id: 5)])
        let viewModel = await loadedViewModel(service: service)

        await viewModel.chooseSolution(.tryMyself, on: offer)

        XCTAssertFalse(viewModel.canChooseSolution(.tryMyself, on: offer))
        XCTAssertEqual(service.choices, [])
    }

    func testContextSwitchAfterTheOfferEndsIt() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer, try contextSwitchMessage(id: 4)])
        let viewModel = await loadedViewModel(service: service)

        XCTAssertFalse(viewModel.canChooseSolution(.tryMyself, on: offer))
    }

    func testLaterMessageOfIrisKeepsTheOfferOpen() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer, try answerMessage(id: 4)])
        let viewModel = await loadedViewModel(service: service)

        XCTAssertTrue(viewModel.canChooseSolution(.tryMyself, on: offer))
    }

    func testUnsentContextBlocksTheChoice() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        let viewModel = await loadedViewModel(service: service)

        viewModel.commitPendingSelection(SessionContext(mode: .lecture, entityId: 9))

        XCTAssertFalse(viewModel.canChooseSolution(.tryMyself, on: offer))
    }

    func testContextOfTheOfferDoesNotBlockTheChoiceBeforeTheSessionIsKnown() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        // Without a session the committed context is unknown, and the pending one carries a name.
        let viewModel = await loadedViewModel(service: service)

        viewModel.commitPendingSelection(SessionContext(mode: .programmingExercise, entityId: 5, entityName: "Exercise"))

        XCTAssertTrue(viewModel.canChooseSolution(.tryMyself, on: offer))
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

        XCTAssertEqual(viewModel.error, failure)
        XCTAssertFalse(viewModel.isAwaitingResponse)
        XCTAssertTrue(viewModel.canChooseSolution(.tryMyself, on: offer))
    }

    // MARK: Ordering

    func testChoicesAreBlockedAndTheIndicatorShowsWhileTheChoiceIsSent() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(id: 3, response: clickResponse("TRY_MYSELF")))
        let gate = Gate(service: service)
        let viewModel = await loadedViewModel(service: service)

        let choosing = Task { await viewModel.chooseSolution(.tryMyself, on: offer) }
        await gate.waitUntilReached()

        XCTAssertFalse(viewModel.canChooseSolution(.showSolution, on: offer))
        XCTAssertTrue(viewModel.isAwaitingResponse)
        gate.open()
        await choosing.value
    }

    func testLateResponseKeepsTheAnswerThatArrivedMeanwhile() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(id: 3, response: clickResponse("TRY_MYSELF")))
        let gate = Gate(service: service)
        let viewModel = await loadedViewModel(service: service)

        let choosing = Task { await viewModel.chooseSolution(.tryMyself, on: offer) }
        await gate.waitUntilReached()
        let newer = [try userMessage(id: 2),
                     try offerMessage(id: 3, response: clickResponse("TRY_MYSELF", answerMessageId: 4)),
                     try answerMessage(id: 4)]
        service.messages = .done(response: newer)
        await viewModel.refreshMessages()
        gate.open()
        await choosing.value

        XCTAssertEqual(viewModel.messages.value, newer)
        XCTAssertFalse(viewModel.isAwaitingResponse)
    }

    func testLateResponseDoesNotUndoAReopeningThatLooksLikeTheOfferBeforeTheChoice() async throws {
        let offer = try offerMessage(id: 3)
        let service = IrisChatHttpServiceStub(messages: [try userMessage(id: 2), offer])
        service.choiceResult = .done(response: try offerMessage(id: 3, response: clickResponse("TRY_MYSELF")))
        let gate = Gate(service: service)
        let viewModel = await loadedViewModel(service: service)

        let choosing = Task { await viewModel.chooseSolution(.tryMyself, on: offer) }
        await gate.waitUntilReached()
        // The run failed fast and the server reopened the offer before the click's response arrived.
        await viewModel.refreshMessages()
        gate.open()
        await choosing.value

        XCTAssertNil(viewModel.messages.value?.last?.solutionOffer?.response)
        XCTAssertFalse(viewModel.isAwaitingResponse)
        XCTAssertTrue(viewModel.canChooseSolution(.tryMyself, on: offer))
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
                              choices: String? = #"["TRY_MYSELF", "SHOW_SOLUTION"]"#,
                              response: String? = nil) throws -> IrisMessageResponseDTO {
        let choicesField = choices.map { #", "choices": \#($0)"# } ?? ""
        let responseField = response.map { #", "response": \#($0)"# } ?? ""
        return try decode(#"""
        {"id": \#(id), "sender": "LLM", "content": [
            {"id": \#(id * 10), "type": "text", "textContent": "Here is why."},
            {"id": \#(id * 10 + 1), "type": "json", "attributes": {
                "type": "solution-offer", "chatMode": "PROGRAMMING_EXERCISE_CHAT", "entityId": 5\#(choicesField)\#(responseField)}}
        ]}
        """#)
    }

    private func userMessage(id: Int) throws -> IrisMessageResponseDTO {
        try decode(#"{"id": \#(id), "sender": "USER", "content": [{"id": \#(id * 10), "type": "text", "textContent": "Question"}]}"#)
    }

    private func answerMessage(id: Int) throws -> IrisMessageResponseDTO {
        try decode(#"{"id": \#(id), "sender": "LLM", "content": [{"id": \#(id * 10), "type": "text", "textContent": "Answer"}]}"#)
    }

    private func contextSwitchMessage(id: Int) throws -> IrisMessageResponseDTO {
        try decode(#"""
        {"id": \#(id), "sender": "CTXSWAP", "content": [
            {"id": \#(id * 10), "type": "json", "attributes": {"transition": "changed", "entityMode": "LECTURE_CHAT", "entityId": 9}}
        ]}
        """#)
    }

    private func decode(_ json: String) throws -> IrisMessageResponseDTO {
        try JSONDecoder().decode(IrisMessageResponseDTO.self, from: Data(json.utf8))
    }
}

/// Holds the stubbed choice request until the test opens it, so a test can act
/// while the request is in flight.
@MainActor
private final class Gate {
    private let reached: AsyncStream<Void>
    private let signalReached: AsyncStream<Void>.Continuation
    private let opened: AsyncStream<Void>
    private let signalOpened: AsyncStream<Void>.Continuation

    init(service: IrisChatHttpServiceStub) {
        (reached, signalReached) = AsyncStream<Void>.makeStream()
        (opened, signalOpened) = AsyncStream<Void>.makeStream()
        service.onChoose = { [signalReached, opened] in
            signalReached.yield()
            for await _ in opened { break }
        }
    }

    func waitUntilReached() async {
        for await _ in reached { break }
    }

    func open() {
        signalOpened.yield()
    }
}
