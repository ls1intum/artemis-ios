import XCTest
@testable import CourseView

/// The files of the assessed commit can be opened without choosing feedback first.
@MainActor
final class ReviewFilesTests: XCTestCase {
    private let commit = String(repeating: "a", count: 40)

    private var path: String {
        "/api/programming/participations/3/repository/commits/\(commit)/files"
    }

    func testOnlyFilesAreListedInAlphabeticalOrder() async {
        let service = ReviewServiceFixture(payloads: [path: #"{"src":"FOLDER","src/B.java":"FILE","README.md":"FILE","src/A.java":"FILE"}"#])
        let selection = ReviewSourceSelection()

        await selection.loadFiles(participationID: 3, commit: commit, service: service)

        XCTAssertEqual(selection.files, ["README.md", "src/A.java", "src/B.java"])
        XCTAssertFalse(selection.filesLoading)
        XCTAssertNil(selection.filesError)
    }

    func testAFileThatIsNotTextIsNotShown() {
        XCTAssertEqual(try ReviewServiceImpl.text(of: "Lorem"), "Lorem")
        XCTAssertThrowsError(try ReviewServiceImpl.text(of: "PK\0")) {
            XCTAssertEqual($0 as? ReviewError, .notText)
            XCTAssertEqual(ReviewError.message(for: $0), "This file is not a text file and cannot be displayed.")
        }
    }

    func testAFailureIsKeptUntilTheNextAttempt() async {
        let selection = ReviewSourceSelection()

        await selection.loadFiles(participationID: 3, commit: commit, service: ReviewServiceFixture())
        XCTAssertEqual(selection.filesError as? ReviewError, .http(404))
        XCTAssertNil(selection.files)

        await selection.loadFiles(participationID: 3, commit: commit, service: ReviewServiceFixture(payloads: [path: "{}"]))
        XCTAssertEqual(selection.files, [])
        XCTAssertNil(selection.filesError)
    }

    func testAnAnswerForAnEarlierResultIsDropped() async {
        let selection = ReviewSourceSelection()
        let service = ReviewServiceFixture { _ in
            await selection.clear()
            return Data(#"{"Old.java":"FILE"}"#.utf8)
        }

        await selection.loadFiles(participationID: 3, commit: commit, service: service)

        XCTAssertNil(selection.files)
        XCTAssertFalse(selection.filesLoading)
    }
}
