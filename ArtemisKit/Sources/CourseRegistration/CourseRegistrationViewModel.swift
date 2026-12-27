import APIClient
import Common
import Foundation
import SharedModels

@MainActor
@Observable
class CourseRegistrationViewModel {
    var registrableCourses: DataState<[SemesterCourses]> = .loading
    var isLoading = false

    var error: UserFacingError? {
        didSet {
            showError = error != nil
        }
    }
    var showError = false

    @ObservationIgnored var successCompletion: () -> Void

    @ObservationIgnored private var startedLoads = 0
    /// The newest load whose courses are shown.
    @ObservationIgnored private var shownLoad = 0

    @ObservationIgnored private let courseRegistrationService: CourseRegistrationService

    init(
        successCompletion: @escaping () -> Void,
        courseRegistrationService: CourseRegistrationService = CourseRegistrationServiceFactory.shared
    ) {
        self.successCompletion = successCompletion
        self.courseRegistrationService = courseRegistrationService
    }

    func reloadRegistrableCourses() async {
        await loadCourses()
    }

    /// Loads the courses. Once courses are shown, a failure keeps them and is reported in an alert.
    func loadCourses() async {
        startedLoads += 1
        let load = startedLoads

        let result = await courseRegistrationService.fetchRegistrableCourses()

        guard !Task.isCancelled, load > shownLoad else {
            return
        }
        switch result {
        case .failure(let error):
            if registrableCourses.value == nil {
                registrableCourses = .failure(error: error)
            } else {
                self.error = error
            }
        case .loading:
            break
        case .done(let courses):
            registrableCourses = .done(response: SemesterCourses.grouping(courses))
            shownLoad = load
        }
    }

    func signUpForCourse(_ course: CourseForEnrollmentDTO) async {
        isLoading = true
        let result = await courseRegistrationService.registerInCourse(courseId: course.id)
        isLoading = false

        switch result {
        case .success:
            successCompletion()
        case .failure(let error):
            self.error = UserFacingError(title: error.localizedDescription)
        default:
            return
        }
    }
}
