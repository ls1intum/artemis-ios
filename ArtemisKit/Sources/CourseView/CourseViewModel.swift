import Foundation
import SharedModels
import Common
import SharedServices

@MainActor
@Observable
class CourseViewModel: BaseViewModel {
    let course: CourseForOverviewDTO
    let availableTabs: CourseAvailableTabsDTO
    var scorePrecision = 1
    var exercisesOverview: DataState<CourseExercisesForOverviewDTO> = .loading
    var lecturesOverview: DataState<[Lecture]> = .loading

    private let courseService: CourseService
    private let reviewService: ReviewService

    var isMessagesVisible: Bool {
        course.courseInformationSharingConfiguration != .disabled
    }

    init(course: CourseForOverviewDTO,
         availableTabs: CourseAvailableTabsDTO,
         courseService: CourseService = CourseServiceFactory.shared,
         reviewService: ReviewService = ReviewServiceFactory.shared) {
        self.course = course
        self.availableTabs = availableTabs
        self.courseService = courseService
        self.reviewService = reviewService
    }
}

extension CourseViewModel {
    func refreshExercises() async {
        let overview = await courseService.getExerciseOverview(courseId: course.id)
        if let precision = try? await reviewService.getScorePrecision(courseId: course.id) {
            scorePrecision = precision
        }
        show(overview, in: \.exercisesOverview)
    }

    func refreshLectures() async {
        show(await courseService.getLectureOverview(courseId: course.id), in: \.lecturesOverview)
    }

    /// A failed refresh keeps what is already shown and is reported in an alert, unless the refresh was cancelled.
    private func show<T>(_ answer: DataState<T>, in state: ReferenceWritableKeyPath<CourseViewModel, DataState<T>>) {
        guard case .failure(let error) = answer, self[keyPath: state].value != nil else {
            self[keyPath: state] = answer
            return
        }
        if !Task.isCancelled {
            presentError(userFacingError: error)
        }
    }
}
