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
        let overview = await courseService.getExerciseOverview(courseId: course.id)
        if let precision = try? await reviewService.getScorePrecision(courseId: course.id) {
            scorePrecision = precision
        }
        exercisesOverview = overview
    }

    func refreshLectures() async {
        lecturesOverview = await courseService.getLectureOverview(courseId: course.id)
    }
}
