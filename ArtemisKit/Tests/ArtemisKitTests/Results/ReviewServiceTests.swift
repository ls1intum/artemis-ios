import APIClient
import Common
import XCTest
@testable import CourseView

final class ReviewServiceTests: XCTestCase {
    func testCodeReferenceKeepsZeroBasedRangeAndRejectsMalformedLocation() {
        let location = ReviewCodeLocation(reference: "file:src/Search.java_line:0-2")
        XCTAssertEqual(location?.file, "src/Search.java")
        XCTAssertEqual(location?.firstLine, 0)
        XCTAssertEqual(location?.lastLine, 2)
        XCTAssertNil(ReviewCodeLocation(reference: "file:src/A.java_line:-1"))
    }

    func testImmutableProgrammingSourceRequiresFullCommit() async throws {
        let service = ReviewServiceImpl()
        do {
            _ = try await service.getSourceFile(participationId: 3, commit: "HEAD", file: "Main.java")
            XCTFail("A branch name selected newer work than the assessed commit")
        } catch {
            XCTAssertEqual(error as? ReviewError, .identity)
        }
    }

    func testFileListRequiresFullCommit() async throws {
        do {
            _ = try await ReviewServiceImpl().getSourceFiles(participationId: 3, commit: "HEAD")
            XCTFail("A branch name listed newer work than the assessed commit")
        } catch {
            XCTAssertEqual(error as? ReviewError, .identity)
        }
    }

    func testSourceFileRequestEncodesFileNameAsQuery() throws {
        let request = ReviewServiceImpl.SourceFileRequest(participationId: 3, commit: String(repeating: "a", count: 40), file: "src/A B.java")
        XCTAssertTrue(request.resourceName.contains("/commits/"))
        XCTAssertEqual(request.params, [URLQueryItem(name: "file", value: "src/A B.java")])
    }

    func testSubmittedFilesOnlyLoadFromTheSignedInServer() throws {
        let base = try XCTUnwrap(URL(string: "https://one.example"))
        let url = { ReviewServiceImpl.fileURL(for: $0, baseURL: base)?.absoluteString }
        XCTAssertEqual(url("/api/core/files/submission.pdf"), "https://one.example/api/core/files/submission.pdf")
        XCTAssertEqual(url("file-upload-exercises/1/report.pdf"), "https://one.example/api/core/files/file-upload-exercises/1/report.pdf")
        XCTAssertEqual(url("https://one.example/api/core/files/a.pdf"), "https://one.example/api/core/files/a.pdf")
        XCTAssertNil(url("https://other.example/a.pdf"))
        XCTAssertNil(url("https://user:secret@one.example/a.pdf"))
        XCTAssertNil(url("http://one.example/a.pdf"))
    }

    func testPermissionFailuresAreToldApartFromMissingResults() {
        XCTAssertEqual(ReviewError(.httpURLResponseError(statusCode: .forbidden, artemisError: nil)), .denied)
        XCTAssertEqual(ReviewError(.httpURLResponseError(statusCode: .unauthorized, artemisError: nil)), .denied)
        XCTAssertEqual(ReviewError(.httpURLResponseError(statusCode: .notFound, artemisError: nil)), .http(404))
        var problem = UserFacingError(title: "Forbidden")
        problem.status = 403
        XCTAssertEqual(ReviewError(.jhipsterError(error: problem)), .denied)
        XCTAssertNil(ReviewError(.networkError(error: URLError(.notConnectedToInternet))))
        XCTAssertEqual(ReviewError.message(for: ReviewError.denied), String(localized: .reviewDenied))
        XCTAssertEqual(ReviewError.message(for: ReviewError.http(404)), String(localized: .reviewNotFound))
        XCTAssertEqual(ReviewError.message(for: URLError(.timedOut)), String(localized: .reviewLoadError))
    }
}
