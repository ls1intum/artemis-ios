import Common
import SharedModels
import XCTest
@testable import Quiz

@MainActor
final class LiveQuizSavingTests: XCTestCase {
    private let service = LiveQuizStub()

    func testLastChangesAreSavedWhenTheQuizEnds() async {
        let viewModel = makeViewModel()
        viewModel.saveAnswer(answer("last change"))

        viewModel.registerSubmit(at: .now)
        await waitUntil("The answers are saved") { viewModel.submissionSuccessful == true }

        XCTAssertEqual(service.requests, [.init(submit: false, answers: [answer("last change")])])
        XCTAssertTrue(viewModel.waitingForResults)
        XCTAssertTrue(viewModel.savedResults)
    }

    func testNothingIsSentWhenEverythingIsSavedAtTheEnd() async {
        let viewModel = makeViewModel()

        viewModel.registerSubmit(at: .now)
        await waitUntil("The quiz is over") { viewModel.submissionSuccessful == true }

        XCTAssertTrue(service.requests.isEmpty)
        XCTAssertTrue(viewModel.waitingForResults)
    }

    func testFailedSaveAtTheEndIsReported() async {
        service.responses = [.failure(error: UserFacingError(title: "offline"))]
        let viewModel = makeViewModel()
        viewModel.saveAnswer(answer("last change"))

        viewModel.registerSubmit(at: .now)
        await waitUntil("The failure is reported") { viewModel.submissionSuccessful == false }

        XCTAssertFalse(viewModel.savedResults)
    }

    func testSaveAtTheEndFollowsARequestThatIsStillRunning() async {
        service.holdsRequests = true
        let viewModel = makeViewModel()
        viewModel.saveAnswer(answer("old"))
        viewModel.startAutoSave()
        viewModel.autoSaveTimer?.fire()
        await waitUntil("The request runs") { self.service.held != nil }
        viewModel.saveAnswer(answer("new"))
        viewModel.autoSaveTimer?.fire()

        viewModel.registerSubmit(at: .now)
        await waitUntil("The quiz is over") { viewModel.waitingForResults }
        XCTAssertEqual(service.requests.count, 1, "The save has to wait for the running request")
        service.holdsRequests = false
        service.release()
        await waitUntil("The answers are saved") { viewModel.submissionSuccessful == true }

        XCTAssertEqual(service.requests.map(\.answers), [[answer("old")], [answer("new")]])
    }

    func testChangesDuringASaveAreSentWithTheNextRequest() async {
        service.holdsRequests = true
        let viewModel = makeViewModel()
        viewModel.saveAnswer(answer("old"))
        viewModel.startAutoSave()
        viewModel.autoSaveTimer?.fire()
        await waitUntil("The request runs") { self.service.held != nil }

        viewModel.saveAnswer(answer("new"))
        let submission = Task { await viewModel.submit() }
        await waitUntil("The submission waits") { viewModel.isSubmitting }
        for _ in 0..<10 {
            await Task.yield()
        }
        XCTAssertEqual(service.requests.count, 1, "The submission has to wait for the running save")
        service.holdsRequests = false
        service.release()
        await submission.value

        XCTAssertEqual(service.requests.map(\.answers), [[answer("old")], [answer("new")]])
    }

    func testAnswersAreLockedWhileTheyAreSubmitted() async {
        service.holdsRequests = true
        let viewModel = makeViewModel()
        viewModel.saveAnswer(answer("final"))
        let submission = Task { await viewModel.submit() }
        await waitUntil("The request runs") { self.service.held != nil }
        XCTAssertTrue(viewModel.isSubmitting)

        service.release()
        await submission.value

        XCTAssertFalse(viewModel.isSubmitting)
    }

    func testAnswersAreUnlockedWhenAFailedSubmissionIsReported() async throws {
        service.responses = [.failure(error: UserFacingError(title: "offline"))]
        let viewModel = makeViewModel()
        var isLockedAtFailure: Bool?
        withObservationTracking {
            _ = viewModel.submissionSuccessful
        } onChange: {
            // The state changes on the main actor, so its observers are called there.
            MainActor.assumeIsolated {
                isLockedAtFailure = viewModel.isSubmitting
            }
        }

        await viewModel.submit()

        XCTAssertFalse(try XCTUnwrap(isLockedAtFailure), "A disabled quiz also disables the buttons of the alert about the failure")
    }

    func testRetryAfterAFailedSaveDoesNotSubmit() async {
        service.responses = [.failure(error: UserFacingError(title: "offline"))]
        let viewModel = makeViewModel()
        viewModel.saveAnswer(answer("draft"))
        viewModel.startAutoSave()
        viewModel.autoSaveTimer?.fire()
        await waitUntil("The save fails") { viewModel.submissionSuccessful == false }

        await viewModel.retry()

        XCTAssertEqual(service.requests.map(\.submit), [false, false])
        XCTAssertTrue(viewModel.savedResults)
        XCTAssertFalse(viewModel.waitingForResults)
        XCTAssertNotNil(viewModel.autoSaveTimer)
    }

    func testRetryAfterAFailedSubmissionSubmits() async throws {
        service.responses = [.failure(error: UserFacingError(title: "offline"))]
        let viewModel = makeViewModel()
        await viewModel.submit()
        XCTAssertEqual(viewModel.autoSaveTimer?.isValid, true, "The answers can still be edited, so they are saved again")

        await viewModel.retry()

        XCTAssertEqual(service.requests.map(\.submit), [true, true])
        XCTAssertTrue(try XCTUnwrap(viewModel.submissionSuccessful))
        XCTAssertNil(viewModel.autoSaveTimer)
    }

    func testRetryAfterTheEndSavesTheAnswers() async throws {
        service.responses = [.failure(error: UserFacingError(title: "offline"))]
        let viewModel = makeViewModel()
        viewModel.saveAnswer(answer("last change"))
        viewModel.registerSubmit(at: .now)
        await waitUntil("The save fails") { viewModel.submissionSuccessful == false }

        await viewModel.retry()

        XCTAssertEqual(service.requests.map(\.submit), [false, false])
        XCTAssertTrue(try XCTUnwrap(viewModel.submissionSuccessful))
    }

    func testClosingTheQuizEndsItsTimersAndReleasesIt() async {
        var viewModel: QuizParticipationViewModel? = QuizParticipationViewModel(
            exercise: QuizExercise(id: 5), courseId: 3, quizService: service) { _ in AsyncStream { _ in } }
        weak let released = viewModel
        viewModel?.registerSubmit(at: .distantFuture)
        viewModel?.startAutoSave()
        let timer = viewModel?.autoSaveTimer
        // The task that waits for the solutions has to run before it can hold the view model.
        await Task.yield()

        await viewModel?.close()
        XCTAssertNil(viewModel?.autoSaveTimer)
        XCTAssertNil(viewModel?.autoSubmitTimer)
        viewModel = nil
        for _ in 0..<100 where released != nil {
            await Task.yield()
        }

        XCTAssertEqual(timer?.isValid, false)
        XCTAssertNil(released)
        XCTAssertTrue(service.requests.isEmpty)
    }

    func testClosingTheQuizSavesUnsavedChangesOnce() async {
        service.responses = [.failure(error: UserFacingError(title: "offline"))]
        let viewModel = makeViewModel()
        viewModel.saveAnswer(answer("draft"))

        await viewModel.close()

        XCTAssertEqual(service.requests, [.init(submit: false, answers: [answer("draft")])])
        XCTAssertNil(viewModel.autoSaveTimer, "A failed save must not start the timer of a closed quiz")
    }
}

private extension LiveQuizSavingTests {
    func makeViewModel() -> QuizParticipationViewModel {
        // Without a due date or a participation the quiz can be started live.
        QuizParticipationViewModel(exercise: QuizExercise(id: 5), courseId: 3, quizService: service) { _ in
            AsyncStream { $0.finish() }
        }
    }

    func answer(_ text: String) -> DTO.SubmittedAnswerFromLiveClient {
        .shortAnswer(.init(quizQuestion: .init(id: 7), submittedTexts: [.init(text: text, spot: .init(id: 71))], _type: .shortAnswer))
    }
}
