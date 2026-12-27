import Common
import Foundation
import Navigation
import SharedModels
import XCTest
@testable import Iris

/// Opening a citation checks the cited slide version first, so each test controls that request.
@MainActor
final class IrisCitationNavigationTests: XCTestCase {
    private let pinnedSlide = "[cite:L:42:2:::Project:Plan:va5]"

    private func citation(_ marker: String) throws -> IrisCitation {
        try XCTUnwrap(IrisCitation.render(marker) { _ in "Source" }.citations.values.first?.first)
    }

    private func viewModel(_ service: IrisChatHttpServiceStub) -> IrisChatViewModel {
        IrisChatViewModel(sessionPath: IrisSessionPath(sessionId: 7, coursePath: CoursePath(id: 3)), session: nil, httpService: service)
    }

    func testPinnedSlideOpensItsPageOnlyWhenTheServerConfirmsTheVersion() async throws {
        let service = IrisChatHttpServiceStub(messages: [])
        let model = viewModel(service)
        let slide = try citation(pinnedSlide)

        service.materialVersion = .done(response: DTO.LectureUnitMaterialVersions(attachmentVersion: 5))
        let current = await model.mediaTarget(for: slide)
        XCTAssertEqual(current?.page, 2)
        XCTAssertEqual(current?.unitId, 42)

        service.materialVersion = .done(response: DTO.LectureUnitMaterialVersions(attachmentVersion: 6))
        let replaced = await model.mediaTarget(for: slide)
        XCTAssertNil(replaced?.page)
        XCTAssertEqual(replaced?.preferredMedia, .slides)

        service.materialVersion = .failure(error: UserFacingError(title: "offline"))
        let unverified = await model.mediaTarget(for: slide)
        XCTAssertNil(unverified?.page)
        XCTAssertEqual(service.materialVersionRequests, [42, 42, 42])
    }

    func testUnpinnedSlideAndVideoOpenWithoutAVersionRequest() async throws {
        let service = IrisChatHttpServiceStub(messages: [])
        let model = viewModel(service)

        let unpinned = await model.mediaTarget(for: try citation("[cite:L:42:2:::Project:Plan]"))
        let video = await model.mediaTarget(for: try citation("[cite:L:43::10:20:Video:Plan:vt5]"))

        XCTAssertEqual(unpinned?.page, 2)
        XCTAssertEqual(video?.preferredMedia, .video)
        XCTAssertTrue(service.materialVersionRequests.isEmpty)
    }

    func testANewerTapSupersedesAPendingVersionCheck() async throws {
        let service = IrisChatHttpServiceStub(messages: [])
        service.materialVersion = .done(response: DTO.LectureUnitMaterialVersions(attachmentVersion: 5))
        let model = viewModel(service)
        let gate = Gate(holding: \.onMaterialVersion, of: service)
        let slide = try citation(pinnedSlide)

        let first = Task { await model.mediaTarget(for: slide) }
        await gate.waitUntilReached()
        service.onMaterialVersion = nil
        let second = await model.mediaTarget(for: slide)
        gate.open()

        let superseded = await first.value
        XCTAssertNil(superseded)
        XCTAssertEqual(second?.page, 2)
    }

    func testLoadingTheSessionProvidesTheCitationMetadata() async throws {
        let service = IrisChatHttpServiceStub(messages: [])
        let metadata = IrisCitationMetaDTO(entityId: 42, lectureTitle: "Lecture", lectureUnitTitle: "Unit", lectureId: 7, courseId: 3)
        service.session = .done(response: IrisSession(id: 7, userId: 1, messages: [], latestSuggestions: nil, title: nil,
                                                      creationDate: Date(timeIntervalSince1970: 0), mode: nil, entityId: 3,
                                                      citationInfo: [metadata]))
        let model = viewModel(service)

        await model.loadMessages()

        XCTAssertEqual(model.citations, [42: metadata])
        XCTAssertEqual(try citation(pinnedSlide).lectureMetadata(in: model.citations), metadata)
    }
}
