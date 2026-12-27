import AVKit
import Foundation
import XCTest
@testable import CourseView

/// How a lecture video starts: where it continues, and that it can be heard.
@MainActor
final class LectureVideoStartTests: XCTestCase {
    private func progress(seconds: Double) throws -> LectureMediaProgress {
        let suite = "lecture-video-start-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let server = try XCTUnwrap(URL(string: "https://artemis.invalid"))
        let progress = LectureMediaProgress(account: "test", server: server, identity: "unit", defaults: defaults)
        progress.save(seconds: seconds)
        return progress
    }

    func testUnfinishedVideoContinuesAtTheSavedPosition() throws {
        XCTAssertEqual(try progress(seconds: 10).resumePosition(duration: 48), 10)
    }

    func testFinishedVideoStartsFromTheBeginning() throws {
        XCTAssertNil(try progress(seconds: 48).resumePosition(duration: 48))
        XCTAssertNil(try progress(seconds: 47.5).resumePosition(duration: 48))
    }

    func testVideoWithoutAPositionOrAKnownDurationStartsFromTheBeginning() throws {
        XCTAssertNil(try progress(seconds: 0).resumePosition(duration: 48))
        XCTAssertNil(try progress(seconds: 10).resumePosition(duration: .nan))
    }

    func testVideoIsAudibleInSilentMode() throws {
        let audio = AVAudioSession.sharedInstance()
        let category = audio.category
        let mode = audio.mode
        // Only restores what the test changed, so a failure does not matter.
        defer { try? audio.setCategory(category, mode: mode) }
        try audio.setCategory(.soloAmbient)

        LectureVideoPlayback.useMediaPlaybackAudio()

        XCTAssertEqual(audio.category, .playback)
    }

    func testLoadingAVideoPreparesTheAudioOnce() async throws {
        var preparations = 0
        let source = try XCTUnwrap(URL(string: "https://example.invalid/lecture.mp4"))
        let snapshot = LectureMediaSession(account: "test", origin: source, token: nil)
        // An empty composition keeps the player from requesting anything.
        let model = LectureVideoPlayback(source: source, identity: UUID().uuidString, snapshot: snapshot, isCurrent: { true },
                                         makeItem: { _ in AVPlayerItem(asset: AVMutableComposition()) },
                                         prepareAudio: { preparations += 1 })
        defer { model.stop() }

        await model.load()

        XCTAssertEqual(preparations, 1)
    }
}
