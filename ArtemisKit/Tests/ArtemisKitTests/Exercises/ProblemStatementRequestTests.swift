import APIClient
import XCTest
@testable import CourseView

final class ProblemStatementRequestTests: XCTestCase {
    func testRenderingReadsWithTheMethodQuery() {
        let request = ProblemStatementServiceImpl.GetRenderedProblemStatementRequest(markdown: "Text", testResults: [], darkMode: false)

        XCTAssertEqual(request.method, .query)
        XCTAssertEqual(request.resourceName, "api/exercise/problem-statement/render")
    }
}
