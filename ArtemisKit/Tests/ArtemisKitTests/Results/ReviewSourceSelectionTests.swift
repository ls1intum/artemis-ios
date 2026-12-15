import Foundation
import SharedModels
import XCTest
@testable import CourseView

final class ReviewSourceSelectionTests: XCTestCase {
    private let reference = ReviewReference(courseID: 1, exerciseID: 2, participationID: 3, submissionID: 4, resultID: 5)
    private let commit = String(repeating: "a", count: 40)

    @MainActor
    func testSourceBRemainsSelectedWhenACompletesLast() async {
        let server = ControlledSourceServer()
        let service = ReviewServiceFixture(source: { try await server.data($0) })
        let selection = ReviewSourceSelection()
        let first = Task { await selection.load(file: "A.java", reference: reference, commit: commit, service: service) }
        await server.waitForRequests(1)
        let second = Task { await selection.load(file: "B.java", reference: reference, commit: commit, service: service) }
        await server.waitForRequests(2)
        await server.complete(file: "B.java", result: .success(Data("B content".utf8)))
        await second.value
        await server.complete(file: "A.java", result: .success(Data("A content".utf8)))
        await first.value
        XCTAssertEqual(selection.loaded?.file, "B.java")
        XCTAssertEqual(selection.loaded?.text, "B content")
        XCTAssertNil(selection.highlight(for: ReviewCodeLocation(reference: "file:A.java_line:0-2")))
    }

    @MainActor
    func testSelectingBImmediatelyClearsAAndFailureDoesNotRestoreOldFile() async {
        let server = ControlledSourceServer()
        let service = ReviewServiceFixture(source: { try await server.data($0) })
        let selection = ReviewSourceSelection()
        let first = Task { await selection.load(file: "A.java", reference: reference, commit: commit, service: service) }
        await server.waitForRequests(1)
        await server.complete(file: "A.java", result: .success(Data("A content".utf8)))
        await first.value
        let second = Task { await selection.load(file: "B.java", reference: reference, commit: commit, service: service) }
        await server.waitForRequests(2)
        XCTAssertNil(selection.loaded)
        await server.complete(file: "B.java", result: .failure(ReviewError.http(404)))
        await second.value
        XCTAssertNil(selection.loaded)
        XCTAssertNotNil(selection.error)
        XCTAssertFalse(selection.loading)
    }
}

/// Answers a source file request only when the test completes it, to control the order of the responses.
private actor ControlledSourceServer {
    private var pending: [String: CheckedContinuation<Data, Error>] = [:]
    private var count = 0
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []

    func data(_ path: String) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let file = URLComponents(string: path)?.queryItems?.first(where: { $0.name == "file" })?.value ?? ""
            pending[file] = continuation
            count += 1
            let ready = waiters.filter { $0.0 <= count }
            waiters.removeAll { $0.0 <= count }
            ready.forEach { $0.1.resume() }
        }
    }

    func waitForRequests(_ target: Int) async {
        if count >= target { return }
        await withCheckedContinuation { waiters.append((target, $0)) }
    }

    func complete(file: String, result: Swift.Result<Data, Error>) {
        pending.removeValue(forKey: file)?.resume(with: result)
    }
}
