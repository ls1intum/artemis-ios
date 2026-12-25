import Common
import Foundation
import UserStore
import XCTest
@testable import CourseView

@MainActor
final class LectureMediaSessionTests: XCTestCase {
    private let session = UserSessionFactory.shared

    override func setUp() async throws {
        try await super.setUp()
        let session = self.session
        let wasLoggedIn = session.isLoggedIn
        let oldUsername = session.username
        let oldToken = session.getToken()
        let wasExpired = session.tokenExpired
        // Ending a session clears the cookies and the URL cache, which the UI thread must not wait for.
        addTeardownBlock {
            await Task.detached(priority: .utility) {
                session.setUserLoggedIn(isLoggedIn: false)
                session.saveUsername(username: oldUsername)
                session.setUserLoggedIn(isLoggedIn: wasLoggedIn)
                session.saveToken(oldToken)
                session.setTokenExpired(expired: wasExpired)
            }.value
        }
        await logIn(as: "lecture-session-test", token: "first-fake-token")
    }

    private func logIn(as username: String, token: String) async {
        let session = self.session
        await Task.detached(priority: .utility) {
            session.setUserLoggedIn(isLoggedIn: false)
            session.saveUsername(username: username)
            session.setUserLoggedIn(isLoggedIn: true)
            session.saveToken(token)
            session.setTokenExpired(expired: false)
        }.value
    }

    func testRenewedTokenKeepsTheMediumOpenAndIsUsedForItsRequests() throws {
        let snapshot = try XCTUnwrap(LectureMediaSession.capture())

        session.saveToken("renewed-fake-token")

        XCTAssertTrue(snapshot.isCurrent)
        XCTAssertEqual(snapshot.policy.token, "renewed-fake-token")
    }

    func testAnotherAccountDoesNotContinueTheMedium() async throws {
        let snapshot = try XCTUnwrap(LectureMediaSession.capture())

        await logIn(as: "another-lecture-session-test", token: "second-fake-token")

        XCTAssertNotNil(LectureMediaSession.capture())
        XCTAssertFalse(snapshot.isCurrent)
        XCTAssertEqual(snapshot.policy.token, "first-fake-token", "The token of another account must never be used")
    }

    func testNewLoginOfTheSameAccountDoesNotContinueTheMedium() async throws {
        let snapshot = try XCTUnwrap(LectureMediaSession.capture())

        await logIn(as: "lecture-session-test", token: "first-fake-token")

        XCTAssertFalse(snapshot.isCurrent)
    }

    func testAnotherServerDoesNotContinueTheMedium() throws {
        let current = try XCTUnwrap(LectureMediaSession.capture())
        let other = LectureMediaSession(account: current.account, origin: try XCTUnwrap(URL(string: "https://artemis.invalid")),
                                        token: current.token, sessionID: current.sessionID)

        XCTAssertTrue(current.isCurrent)
        XCTAssertFalse(other.isCurrent)
    }

    func testLogoutEndsTheMedium() async throws {
        let snapshot = try XCTUnwrap(LectureMediaSession.capture())
        let session = self.session

        await Task.detached(priority: .utility) { session.setUserLoggedIn(isLoggedIn: false) }.value

        XCTAssertFalse(snapshot.isCurrent)
    }
}
