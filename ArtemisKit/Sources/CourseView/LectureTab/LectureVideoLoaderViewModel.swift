import Common
import Foundation
import Observation

/// Decides what plays the video of a unit. The server hands out a stream for a TUM Live page, which the native player
/// can show. Every other page, and a page whose stream is unavailable, is shown as a website.
@MainActor
@Observable
final class LectureVideoLoaderViewModel {
    let page: URL
    /// The login that opened the video. A stream that was requested for it must not play for another one.
    let snapshot: LectureMediaSession?
    /// What to show, or nil while the server is asked for a stream.
    private(set) var source: URL?

    private let unitId: Int64
    private let lectureService: LectureService

    init(unitId: Int64, page: URL, lectureService: LectureService = LectureServiceFactory.shared,
         snapshot: LectureMediaSession? = .capture()) {
        self.unitId = unitId
        self.page = page
        self.lectureService = lectureService
        self.snapshot = snapshot
        source = LectureMediaSource.classify(page) == .web ? nil : page
    }

    func load() async {
        guard source == nil else { return }
        let stream = await lectureService.getVideoStream(lectureUnitId: unitId)
        guard !Task.isCancelled, source == nil else { return }
        // The server signs the address for the login that asked, and a server without the endpoint answers with an error.
        source = snapshot?.isCurrent == true ? stream.value ?? page : page
    }

    func streamDidFail() {
        guard source != page, LectureMediaSource.classify(page) == .web else { return }
        source = page
    }
}
