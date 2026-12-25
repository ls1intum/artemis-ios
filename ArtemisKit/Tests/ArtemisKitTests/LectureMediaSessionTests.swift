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

    func testRenewedTokenKeepsTheMediumOpen() throws {
        let snapshot = try XCTUnwrap(LectureMediaSession.capture())
        let beforeRenewal = LectureMediaSession(account: snapshot.account, origin: snapshot.origin, token: "former-fake-token",
                                                sessionID: snapshot.sessionID)

        XCTAssertTrue(beforeRenewal.isCurrent)
    }

    // The keychain that holds the token is not available to the test host, so these tests pass the login themselves.
    func testRequestsUseTheRenewedTokenOfTheSameLoginOnly() throws {
        let origin = try XCTUnwrap(URL(string: "https://artemis.example.org"))
        let login = UUID()
        let opened = LectureMediaSession(account: "student", origin: origin, token: "first", sessionID: login)

        let renewed = LectureMediaSession(account: "student", origin: origin, token: "renewed", sessionID: login)
        XCTAssertEqual(opened.policy(for: renewed).token, "renewed")

        let otherAccount = LectureMediaSession(account: "other", origin: origin, token: "second", sessionID: login)
        let otherLogin = LectureMediaSession(account: "student", origin: origin, token: "second", sessionID: UUID())
        for other in [otherAccount, otherLogin, nil] {
            XCTAssertEqual(opened.policy(for: other).token, "first", "The token of another login must never be used")
        }
    }

    func testAnotherAccountDoesNotContinueTheMedium() async throws {
        let snapshot = try XCTUnwrap(LectureMediaSession.capture())

        await logIn(as: "another-lecture-session-test", token: "second-fake-token")

        XCTAssertNotNil(LectureMediaSession.capture())
        XCTAssertFalse(snapshot.isCurrent)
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
