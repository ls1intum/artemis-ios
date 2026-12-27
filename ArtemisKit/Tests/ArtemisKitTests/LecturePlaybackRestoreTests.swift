import AVKit
import XCTest
@testable import CourseView

@MainActor
final class LecturePlaybackRestoreTests: XCTestCase {
    func testUnfinishedSeekCannotEnablePlaybackOrOverwriteSavedPosition() async throws {
        try await exerciseRestore(completion: false, failure: false, timeout: false)
    }
    func testSeekCompletionAfterFailureCannotRemoveRetry() async throws {
        try await exerciseRestore(completion: true, failure: true, timeout: false)
    }
    func testSeekCompletionAfterDeadlineCannotRemoveRetry() async throws {
        try await exerciseRestore(completion: true, failure: false, timeout: true)
    }

    private func exerciseRestore(completion finished: Bool, failure: Bool, timeout: Bool) async throws {
        let fixture = try await MediaHTTPFixture.start()
        defer { fixture.stop() }
        let snapshot = LectureMediaSession(account: "restore-test", origin: fixture.base, token: nil)
        let identity = UUID().uuidString
        snapshot.progress(identity: identity).save(seconds: 10)
        var completion: ((Bool) -> Void)?
        // The deadline passes when the test says so, not after a wait on the clock.
        let deadline = AsyncStream<Void>.makeStream()
        let model = LectureVideoPlayback(source: fixture.base.appending(path: "video.mp4"), identity: identity,
                                         snapshot: snapshot, isCurrent: { true }, makeItem: { ReadyMediaItem(url: $0) },
                                         seek: { _, _, callback in completion = callback }, preparationTimeout: .seconds(40),
                                         sleep: { _ in
            guard timeout else { try await Task.sleep(for: .seconds(40)); return }
            for await _ in deadline.stream { return }
        })
        defer { model.stop() }
        await model.load()
        for _ in 0..<100 where completion == nil { await Task.yield() }
        let callback = try XCTUnwrap(completion)
        if failure {
            NotificationCenter.default.post(name: .AVPlayerItemFailedToPlayToEndTime, object: model.player?.currentItem)
            try await waitForFailure(of: model)
        }
        if timeout {
            deadline.continuation.yield()
            try await waitForFailure(of: model)
        }
        callback(finished)
        // The completion runs on the main actor, so it is done after these yields.
        for _ in 0..<20 { await Task.yield() }
        if case .failed = model.state {} else { XCTFail("A failed or unfinished restore must retain Retry") }
        XCTAssertEqual(snapshot.progress(identity: identity).seconds, 10)
    }

    /// The deadline passes outside the main actor, so a number of yields cannot tell when the playback has seen it.
    private func waitForFailure(of model: LectureVideoPlayback) async throws {
        for _ in 0..<1000 {
            if case .failed = model.state { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("The playback did not fail")
    }
}

private final class ReadyMediaItem: AVPlayerItem {
    override var status: AVPlayerItem.Status { .readyToPlay }
    override var duration: CMTime { CMTime(seconds: 48, preferredTimescale: 600) }
}
