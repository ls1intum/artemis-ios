import APIClient
import Common
import Foundation
import SharedModels
import XCTest
@testable import CourseView

/// Downloading the merged PDF of a lecture no longer completes its units on the server, so the app asks for that.
@MainActor
final class LectureMergedAttachmentTests: XCTestCase {
    private struct Service: LectureService {
        let file: DataState<LectureAttachmentFile>
        let links = Locked<[String]>([])
        let completion: @Sendable (Int) async -> NetworkResponse

        func getAttachmentFile(link: String, name: String?) async -> DataState<LectureAttachmentFile> {
            links.value.append(link)
            return file
        }
        func completeMergedAttachmentUnits(lectureId: Int) async -> NetworkResponse { await completion(lectureId) }
        func getLecturesWithSlides(courseId: Int) async -> DataState<[LectureMediaDetails]> { .loading }
        func getLectureDetails(lectureId: Int) async -> DataState<LectureMediaDetails> { .loading }
        func getVideoStream(lectureUnitId: Int64) async -> DataState<URL> { .loading }
        func updateLectureUnitCompletion(lectureId: Int, lectureUnitId: Int64, completed: Bool) async -> NetworkResponse { .loading }
        func getAssociatedChannel(for lectureId: Int, in courseId: Int) async -> DataState<Channel> { .loading }
    }

    private let file = LectureAttachmentFile(url: URL(fileURLWithPath: "/slides.pdf"), studentVersion: false)

    func testLoadedFileCompletesItsUnitsAndIgnoresAServerThatDoesNotKnowTheRequest() async {
        let completed = expectation(description: "The units are completed")
        let service = Service(file: .done(response: file)) { lectureId in
            XCTAssertEqual(lectureId, 5)
            completed.fulfill()
            return .failure(error: UserFacingError(title: "Not found"))
        }

        let result = await service.getMergedAttachmentFile(lectureId: 5, name: "Lecture")
        await fulfillment(of: [completed], timeout: 5)

        XCTAssertEqual(result.value?.url, file.url)
        XCTAssertEqual(service.links.value, ["/api/core/files/attachments/lectures/5/merge-pdf?markAsCompleted=false"])
    }

    func testFileThatFailedToLoadCompletesNothing() async {
        let completed = expectation(description: "The units are completed")
        completed.isInverted = true
        let service = Service(file: .failure(error: UserFacingError(title: "Offline"))) { _ in
            completed.fulfill()
            return .success
        }

        let result = await service.getMergedAttachmentFile(lectureId: 5, name: "Lecture")
        await fulfillment(of: [completed], timeout: 0.2)

        XCTAssertNil(result.value)
    }

    func testCompletionIsPutToTheMergedFile() {
        let request = LectureServiceImpl.CompleteMergedAttachmentUnitsRequest(lectureId: 5)

        XCTAssertEqual(request.method, .put)
        XCTAssertEqual(request.resourceName, "api/core/files/attachments/lectures/5/merge-pdf/completion")
    }
}
