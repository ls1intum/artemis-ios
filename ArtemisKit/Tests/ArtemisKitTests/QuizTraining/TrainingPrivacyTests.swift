import Common
import SharedModels
import XCTest
@testable import Quiz

@MainActor
final class TrainingPrivacyTests: XCTestCase {
    func testUserWithoutChoiceIsAskedAndNothingIsWrittenBeforeTheAnswer() async throws {
        let service = TrainingStub(pages: [])
        service.leaderboard = .done(response: try leaderboard(hasUserSetSettings: false))
        service.visibility = .done(response: nil)
        let model = LeaderboardViewModel(courseId: 7, quizService: service)

        await model.loadLeaderboard()
        await model.loadLeaderboard()

        XCTAssertTrue(model.needsVisibilityChoice)
        XCTAssertEqual(service.visibilityWrites, [])

        await model.setVisibility(false)

        XCTAssertFalse(model.needsVisibilityChoice)
        XCTAssertFalse(try XCTUnwrap(model.isVisibleInLeaderboard))
        XCTAssertEqual(service.visibilityWrites, [false])
    }

    func testExistingChoiceIsShownAndNeverChangedByReads() async throws {
        for visibility in [false, true] {
            let service = TrainingStub(pages: [])
            service.leaderboard = .done(response: try leaderboard(hasUserSetSettings: true))
            service.visibility = .done(response: visibility)
            let model = LeaderboardViewModel(courseId: 7, quizService: service)

            await model.loadLeaderboard()

            XCTAssertFalse(model.needsVisibilityChoice)
            XCTAssertEqual(model.isVisibleInLeaderboard, visibility)
            XCTAssertEqual(service.visibilityWrites, [])
        }
    }

    func testFailedUpdateKeepsTheQuestionOpenAndReportsTheFailure() async throws {
        let service = TrainingStub(pages: [])
        service.leaderboard = .done(response: try leaderboard(hasUserSetSettings: false))
        service.visibility = .done(response: nil)
        service.failVisibilityUpdate = true
        let model = LeaderboardViewModel(courseId: 7, quizService: service)
        await model.loadLeaderboard()

        await model.setVisibility(true)

        XCTAssertTrue(model.needsVisibilityChoice)
        XCTAssertTrue(model.visibilityUpdateFailed)
        XCTAssertNil(model.isVisibleInLeaderboard)
    }

    func testVisibilityIsNotRequestedWhenTheLeaderboardFailedToLoad() async {
        let service = TrainingStub(pages: [])
        service.leaderboard = .failure(error: .init(title: "offline"))
        service.visibility = .done(response: true)
        let model = LeaderboardViewModel(courseId: 7, quizService: service)

        await model.loadLeaderboard()

        XCTAssertNil(model.isVisibleInLeaderboard)
        XCTAssertFalse(model.needsVisibilityChoice)
    }

    private func leaderboard(hasUserSetSettings: Bool) throws -> DTO.LeaderboardWithCurrentUserEntry {
        let json = """
        {"hasUserSetSettings":\(hasUserSetSettings),"currentTime":"2026-01-01T00:00:00Z","leaderboardEntries":[],
        "currentUserEntry":{"userName":"Student","dueDate":"2026-01-01T00:00:00Z"}}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DTO.LeaderboardWithCurrentUserEntry.self, from: Data(json.utf8))
    }
}
