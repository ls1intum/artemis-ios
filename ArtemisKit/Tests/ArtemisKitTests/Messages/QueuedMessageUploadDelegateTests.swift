import XCTest
@testable import Messages

/// The system's handler for the events of a background launch is called only after every finished upload was handled,
/// so the app is not suspended while it records a result, and an upload is known as received before it is handled.
@MainActor
final class QueuedMessageUploadDelegateTests: XCTestCase {
    func testTheTagOfAnUploadSurvivesAsItsDescription() throws {
        let tag = QueuedMessageUploadTag(clientID: UUID(), attemptID: UUID(), sessionID: UUID())
        let task = try makeTask(tag: tag)

        XCTAssertEqual(QueuedMessageUploadDelegate.tag(of: task), tag)
    }

    func testTheSystemHandlerWaitsUntilEveryFinishedUploadWasHandled() async throws {
        let delegate = QueuedMessageUploadDelegate()
        let handling = Handling()
        let handled = expectation(description: "the upload was handled")
        delegate.setRecipient(completion: { _, _ in
            await handling.hold()
            handled.fulfill()
        }, eventsDelivered: {})
        let systemHandler = expectation(description: "the system handler was called")
        delegate.setSystemCompletionHandler { systemHandler.fulfill() }
        let tag = QueuedMessageUploadTag(clientID: UUID(), attemptID: UUID(), sessionID: UUID())
        let task = try makeTask(tag: tag)

        delegate.urlSession(URLSession.shared, task: task, didCompleteWithError: URLError(.notConnectedToInternet))
        XCTAssertTrue(delegate.hasReceived(attemptID: tag.attemptID), "Received before the main actor handles it")
        delegate.urlSessionDidFinishEvents(forBackgroundURLSession: URLSession.shared)
        try await Task.sleep(for: .milliseconds(100))
        let wasCalledEarly = await handling.isHeld
        XCTAssertTrue(wasCalledEarly)

        await handling.release()

        await fulfillment(of: [handled, systemHandler], timeout: 2, enforceOrder: true)
    }

    func testTheSystemHandlerIsCalledAtOnceWithoutUploadsInProgress() async {
        let delegate = QueuedMessageUploadDelegate()
        let eventsDelivered = expectation(description: "the events were delivered")
        delegate.setRecipient(completion: { _, _ in }, eventsDelivered: { eventsDelivered.fulfill() })
        let systemHandler = expectation(description: "the system handler was called")
        delegate.setSystemCompletionHandler { systemHandler.fulfill() }

        delegate.urlSessionDidFinishEvents(forBackgroundURLSession: URLSession.shared)

        await fulfillment(of: [eventsDelivered, systemHandler], timeout: 2, enforceOrder: true)
    }

    private func makeTask(tag: QueuedMessageUploadTag) throws -> URLSessionTask {
        let task = URLSession.shared.dataTask(with: try XCTUnwrap(URL(string: "https://artemis.example/api")))
        task.taskDescription = String(bytes: try JSONEncoder().encode(tag), encoding: .utf8)
        return task
    }
}

/// Holds the handling of an upload until the test releases it.
private actor Handling {
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var isHeld = false

    func hold() async {
        isHeld = true
        await withCheckedContinuation { continuation = $0 }
        isHeld = false
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}
