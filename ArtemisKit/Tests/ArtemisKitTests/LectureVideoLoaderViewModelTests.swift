import Common
import Foundation
import SharedModels
import UserStore
import XCTest
@testable import CourseView

/// The server hands out the stream of a TUM Live page. Whatever has no stream is shown as a website.
@MainActor
final class LectureVideoLoaderViewModelTests: XCTestCase {
    private final class Service: LectureService {
        let requestedUnits = Locked<[Int64]>([])
        private let stream: DataState<URL>

        init(stream: DataState<URL>) {
            self.stream = stream
        }

        func getVideoStream(lectureUnitId: Int64) async -> DataState<URL> {
            requestedUnits.value.append(lectureUnitId)
            return stream
        }
        func getLectureDetails(lectureId: Int) async -> DataState<LectureMediaDetails> { .loading }
        func getLecturesWithSlides(courseId: Int) async -> DataState<[LectureMediaDetails]> { .loading }
        func getAttachmentFile(link: String, name: String?) async -> DataState<LectureAttachmentFile> { .loading }
        func updateLectureUnitCompletion(lectureId: Int, lectureUnitId: Int64, completed: Bool) async -> NetworkResponse { .success }
        func completeMergedAttachmentUnits(lectureId: Int) async -> NetworkResponse { .success }
        func getAssociatedChannel(for lectureId: Int, in courseId: Int) async -> DataState<Channel> { .loading }
    }

    private let page = URL(string: "https://live.example.org/w/course/1")!
    private let stream = URL(string: "https://stream.example.org/lecture/playlist.m3u8?signature=fake")!

    /// The session of the test host has to look like a login, as a stream belongs to the login that asked for it.
    private func currentSession() throws -> LectureMediaSession {
        let session = UserSessionFactory.shared
        let wasLoggedIn = session.isLoggedIn
        let oldUsername = session.username
        let wasExpired = session.tokenExpired
        session.saveUsername(username: "lecture-stream-test")
        session.setUserLoggedIn(isLoggedIn: true)
        session.setTokenExpired(expired: false)
        // Ending a session clears the cookies and the URL cache, which the UI thread must not wait for.
        addTeardownBlock {
            await Task.detached(priority: .utility) {
                session.saveUsername(username: oldUsername)
                session.setUserLoggedIn(isLoggedIn: wasLoggedIn)
                session.setTokenExpired(expired: wasExpired)
            }.value
        }
        return try XCTUnwrap(LectureMediaSession.capture())
    }

    func testPageWithAStreamPlaysTheStream() async throws {
        let service = Service(stream: .done(response: stream))
        let model = LectureVideoLoaderViewModel(unitId: 5, page: page, lectureService: service, snapshot: try currentSession())
        XCTAssertNil(model.source, "The website must not load before the server answered")

        await model.load()

        XCTAssertEqual(model.source, stream)
        XCTAssertEqual(service.requestedUnits.value, [5])
    }

    func testPageWithoutAStreamIsShownAsAWebsite() async throws {
        let service = Service(stream: .failure(error: UserFacingError(title: "Not found")))
        let model = LectureVideoLoaderViewModel(unitId: 5, page: page, lectureService: service, snapshot: try currentSession())

        await model.load()

        XCTAssertEqual(model.source, page)
    }

    func testStreamThatCannotBePlayedFallsBackToTheWebsite() async throws {
        let service = Service(stream: .done(response: stream))
        let model = LectureVideoLoaderViewModel(unitId: 5, page: page, lectureService: service, snapshot: try currentSession())
        await model.load()

        model.streamDidFail()

        XCTAssertEqual(model.source, page)
    }

    func testStreamOfAnotherLoginIsNotPlayed() async throws {
        _ = try currentSession()
        let other = LectureMediaSession(account: "another-account", origin: page, token: nil)
        let service = Service(stream: .done(response: stream))
        let model = LectureVideoLoaderViewModel(unitId: 5, page: page, lectureService: service, snapshot: other)

        await model.load()

        XCTAssertEqual(model.source, page)
    }

    func testVideoFilePlaysWithoutAskingForAStream() async throws {
        let file = try XCTUnwrap(URL(string: "https://example.org/lecture.mp4"))
        let service = Service(stream: .done(response: stream))
        let model = LectureVideoLoaderViewModel(unitId: 5, page: file, lectureService: service, snapshot: nil)

        await model.load()
        model.streamDidFail()

        XCTAssertEqual(model.source, file)
        XCTAssertEqual(service.requestedUnits.value, [])
    }

    func testOnlyThePlaylistOfTheServersAnswerIsAStream() {
        XCTAssertEqual(LectureServiceImpl.streamURL(from: "\(stream.absoluteString)\n"), stream)
        XCTAssertNil(LectureServiceImpl.streamURL(from: ""))
        XCTAssertNil(LectureServiceImpl.streamURL(from: "<html></html>"))
        XCTAssertNil(LectureServiceImpl.streamURL(from: "file:///lecture/playlist.m3u8"))
        XCTAssertEqual(LectureServiceImpl.GetVideoStreamRequest(lectureUnitId: 5).resourceName, "api/lecture/lecture-units/5/playlist")
    }
}
