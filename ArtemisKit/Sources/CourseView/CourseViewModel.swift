import Foundation
import Navigation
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

    /// Count the refreshes, so that a late answer never replaces a newer one.
    @ObservationIgnored private var exercisesRefresh = 0
    @ObservationIgnored private var lecturesRefresh = 0
    private let courseService: CourseService
    private let reviewService: ReviewService

    var isMessagesVisible: Bool {
        course.courseInformationSharingConfiguration != .disabled
    }

    var webLink: SharedWebLink? {
        ArtemisWebLinks().map { SharedWebLink(title: course.title, url: $0.course(id: course.id)) }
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
        exercisesRefresh += 1
        let refresh = exercisesRefresh
        let overview = await courseService.getExerciseOverview(courseId: course.id)
        let precision = try? await reviewService.getScorePrecision(courseId: course.id)
        guard refresh == exercisesRefresh else { return }
        if let precision {
            scorePrecision = precision
        }
        show(overview, in: \.exercisesOverview)
    }

    func refreshLectures() async {
        lecturesRefresh += 1
        let refresh = lecturesRefresh
        let overview = await courseService.getLectureOverview(courseId: course.id)
        guard refresh == lecturesRefresh else { return }
        show(overview, in: \.lecturesOverview)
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
