import Common
import CourseRegistration
import Foundation
import SharedModels
import SharedServices
import SwiftUI
import UserStore

@MainActor
@Observable
class DashboardViewModel {

    var searchText = ""
    var sortOrder = SortOrder.forward
    var coursesForDashboard: DataState<CoursesForDashboardDTO> = DataState.loading
    var filteredCourses: [CourseForDashboardDTO] {
        // The courses are sorted by title when they are loaded.
        let courses = coursesForDashboard.value?.courses ?? []
        let sortedCourses = sortOrder == .forward ? courses : courses.reversed()
        guard !searchText.isEmpty else {
            return sortedCourses
        }
        return sortedCourses.filter {
            $0.course.displayTitle.localizedStandardContains(searchText)
        }
    }

    var recentCourseIds: [Int] {
        get {
            access(keyPath: \.recentCourseIds)
            return UserDefaults.standard.array(forKey: "recentCourseIds") as? [Int] ?? []
        }
        set {
            withMutation(keyPath: \.recentCourseIds) {
                UserDefaults.standard.setValue(newValue, forKey: "recentCourseIds")
            }
        }
    }

    var recentCourses: [CourseForDashboardDTO] {
        guard let courses = coursesForDashboard.value?.courses, courses.count > 3 else {
            return []
        }
        return recentCourseIds.compactMap { id in
            courses.first { $0.id == id }
        }
    }

    /// The courses below the recent ones, which are not listed a second time. A search shows no recent courses, so it lists every match.
    var otherCourses: [CourseForDashboardDTO] {
        guard searchText.isEmpty else {
            return filteredCourses
        }
        let recentIds = Set(recentCourses.map(\.id))
        return filteredCourses.filter { !recentIds.contains($0.id) }
    }

    var error: UserFacingError?
    var showError = false
    var isCourseRegistrationPresented = false

    @ObservationIgnored private var startedLoads = 0
    /// The newest load whose courses are shown.
    @ObservationIgnored private var shownLoad = 0

    /// Nil for the service of the app.
    let courseRegistrationService: CourseRegistrationService?
    private let courseService: CourseService
    private let sessionID: () -> UUID?

    init(courseService: CourseService = CourseServiceFactory.shared,
         courseRegistrationService: CourseRegistrationService? = nil,
         sessionID: @escaping () -> UUID? = { UserSessionFactory.shared.sessionID }) {
        self.courseService = courseService
        self.courseRegistrationService = courseRegistrationService
        self.sessionID = sessionID
    }

    /// Loads the courses. Once courses are shown, a failure keeps them and is reported in an alert, unless
    /// another screen covers the courses by then or the user has signed out.
    func loadCourses(isCovered: () -> Bool = { false }) async {
        startedLoads += 1
        let load = startedLoads
        let session = sessionID()

        let result = await courseService.getCourses()

        guard !Task.isCancelled, load > shownLoad else {
            return
        }
        switch result {
        case .loading:
            break
        case .failure(let error):
            guard coursesForDashboard.value != nil else {
                coursesForDashboard = .failure(error: error)
                return
            }
            if !isCovered() && sessionID() == session {
                self.error = error
                showError = true
            }
        case .done(var response):
            response.courses?.sort {
                $0.course.displayTitle.localizedStandardCompare($1.course.displayTitle) == .orderedAscending
            }
            coursesForDashboard = .done(response: response)
            shownLoad = load
        }
    }

    func addToRecents(courseId: Int) {
        if recentCourseIds.contains(courseId) {
            // Remove it here and insert it back at the beginning
            // so that it will be discarded last
            recentCourseIds.removeAll { $0 == courseId }
        }
        if recentCourseIds.count >= 3 {
            recentCourseIds.removeLast()
        }
        recentCourseIds.insert(courseId, at: 0)
    }
}

extension Course {
    /// The title, or a placeholder for a course without one.
    var displayTitle: String {
        guard let title, !title.allSatisfy(\.isWhitespace) else {
            return String(localized: .courseWithoutTitle)
        }
        return title
    }
}

// MARK: Array+RawRepresentable
// Needed for @AppStorage with a Codable array
extension Array: @retroactive RawRepresentable where Element: Codable {
    public init?(rawValue: String) {
        guard let result = try? JSONDecoder().decode([Element].self, from: Data(rawValue.utf8)) else {
            return nil
        }
        self = result
    }

    public var rawValue: String {
        guard let data = try? JSONEncoder().encode(self) else { return "[]" }
        return String(bytes: data, encoding: .utf8) ?? "[]"
    }
}
