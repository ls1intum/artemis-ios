import Foundation
import SharedModels
import APIClient
import Common

final class CourseRegistrationServiceImpl: CourseRegistrationService {

    private let client = APIClient()

    struct FetchRegistrableCoursesRequest: APIRequest {
        typealias Response = [CourseForEnrollmentDTO]

        var method: HTTPMethod {
            return .get
        }

        var resourceName: String {
            return "api/course/courses/for-enrollment"
        }
    }

    func fetchRegistrableCourses() async -> DataState<[CourseForEnrollmentDTO]> {
        let result = await client.sendRequest(FetchRegistrableCoursesRequest())

        switch result {
        case .success((let response, _)):
            return .done(response: response)
        case .failure(let error):
            return .failure(error: UserFacingError(error: error))
        }
    }

    struct RegisterCourseRequest: APIRequest {
        typealias Response = RawResponse

        var courseId: Int

        var method: HTTPMethod {
            return .post
        }

        var resourceName: String {
            return "api/course/courses/\(courseId)/enroll"
        }
    }

    func registerInCourse(courseId: Int) async -> NetworkResponse {
        let result = await client.sendRequest(RegisterCourseRequest(courseId: courseId))

        switch result {
        case .success:
            return .success
        case .failure(let error):
            return .failure(error: UserFacingError(error: error))
        }
    }
}
