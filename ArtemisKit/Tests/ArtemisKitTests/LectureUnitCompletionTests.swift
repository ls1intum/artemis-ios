import Common
import Foundation
import SharedModels
import XCTest
@testable import CourseView

/// The overview of a lecture shows what the server knows about its units, and it stays usable while a refresh fails.
@MainActor
final class LectureUnitCompletionTests: XCTestCase {
    private final class Service: LectureService {
        private let answers: Locked<[DataState<LectureMediaDetails>]>
        private let completion: NetworkResponse

        init(answers: [DataState<LectureMediaDetails>], completion: NetworkResponse = .success) {
            self.answers = Locked(answers)
            self.completion = completion
        }

        func getLectureDetails(lectureId: Int) async -> DataState<LectureMediaDetails> {
            guard !answers.value.isEmpty else { return .failure(error: UserFacingError(title: "Offline")) }
            return answers.value.removeFirst()
        }
        func getLecturesWithSlides(courseId: Int) async -> DataState<[LectureMediaDetails]> { .done(response: []) }
        func getAttachmentFile(link: String, name: String?) async -> DataState<LectureAttachmentFile> { .loading }
        func getVideoStream(lectureUnitId: Int64) async -> DataState<URL> { .loading }
        func updateLectureUnitCompletion(lectureId: Int, lectureUnitId: Int64, completed: Bool) async -> NetworkResponse { completion }
        func completeMergedAttachmentUnits(lectureId: Int) async -> NetworkResponse { .success }
        func getAssociatedChannel(for lectureId: Int, in courseId: Int) async -> DataState<Channel> { .loading }
    }

    private func details(completed: Bool) throws -> DataState<LectureMediaDetails> {
        let json = #"{"id": 2, "lectureUnits": [{"type": "text", "id": 5, "name": "Unit", "visibleToStudents": true, "completed": \#(completed)}]}"#
        return .done(response: try JSONDecoder().decode(LectureMediaDetails.self, from: Data(json.utf8)))
    }

    private func makeModel(service: Service, isCurrent: @escaping () -> Bool = { true }) -> LectureDetailViewModel {
        let course = Course(id: 1, courseInformationSharingConfiguration: .communicationAndMessaging)
        return LectureDetailViewModel(course: CourseForOverviewDTO(course: course), lectureId: 2, lectureService: service, isCurrent: isCurrent)
    }

    func testReloadedLectureShowsTheNewCompletionOfItsUnits() async throws {
        let model = makeModel(service: Service(answers: [try details(completed: false), try details(completed: true)]))
        await model.loadLecture()
        XCTAssertFalse(model.isCompleted(unitId: 5))

        await model.loadLecture()

        XCTAssertTrue(model.isCompleted(unitId: 5))
    }

    func testAcceptedCompletionShowsBeforeTheLectureIsReloaded() async throws {
        let model = makeModel(service: Service(answers: [try details(completed: false)]))
        await model.loadLecture()
        let unit = try XCTUnwrap(model.lecture.value?.lectureUnits?.first)

        await model.updateLectureUnitCompletion(lectureUnit: unit, completed: true)

        XCTAssertTrue(model.isCompleted(unitId: 5))
    }

    func testRejectedCompletionKeepsTheUnitAsItIs() async throws {
        let model = makeModel(service: Service(answers: [try details(completed: false)],
                                               completion: .failure(error: UserFacingError(title: "Offline"))))
        await model.loadLecture()
        let unit = try XCTUnwrap(model.lecture.value?.lectureUnits?.first)

        await model.updateLectureUnitCompletion(lectureUnit: unit, completed: true)

        XCTAssertFalse(model.isCompleted(unitId: 5))
        XCTAssertTrue(model.showError)
    }

    func testFailedReloadKeepsTheLectureAndShowsTheError() async throws {
        let model = makeModel(service: Service(answers: [try details(completed: true)]))
        await model.loadLecture()

        await model.loadLecture()

        XCTAssertEqual(model.lecture.value?.id, 2)
        XCTAssertTrue(model.showError)
    }

    func testReloadAfterTheSessionChangedRemovesTheLecture() async throws {
        let isCurrent = Locked(true)
        let model = makeModel(service: Service(answers: [try details(completed: true)]), isCurrent: { isCurrent.value })
        await model.loadLecture()
        isCurrent.value = false

        await model.loadLecture()

        XCTAssertNil(model.lecture.value)
    }

    func testOverviewOffersIrisForALectureWithoutFurtherInformation() async throws {
        let model = makeModel(service: Service(answers: [try details(completed: false)]))
        await model.loadLecture()
        let lecture = try XCTUnwrap(model.lecture.value)

        XCTAssertTrue(model.showsOverview(of: lecture, offersIris: true))
        XCTAssertFalse(model.showsOverview(of: lecture, offersIris: false))
    }
}
